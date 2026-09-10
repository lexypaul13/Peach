import Foundation
import Observation

@MainActor @Observable final class MeetingChatViewModel {
    var draft = ""
    private(set) var selectedID: UUID?
    private(set) var scope: ChatScope = .allMeetings
    private(set) var stage: String?
    private(set) var error: String?
    private(set) var isBusy = false
    private var errorMessageID: UUID?
    private(set) var history: [MeetingConversation] = []
    private(set) var meetings: [Meeting] = []
    let isPreview: Bool
    @ObservationIgnored private let repository: any MeetingLibraryRepositoryProtocol
    @ObservationIgnored private let service: any MeetingChatService
    @ObservationIgnored private let coordinator: MeetingAICoordinator?
    @ObservationIgnored private let changed: () -> Void
    @ObservationIgnored private var indexingTask: Task<Void, Never>?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var runID: UUID?
    @ObservationIgnored private var sourceSnapshot: [ChatMeetingRevision]?
    @ObservationIgnored private var lastCheckpoint = Date.distantPast
    @ObservationIgnored private var pendingText = ""
    private(set) var visibleText = ""
    var conversation: MeetingConversation? { history.first { $0.id == selectedID } }
    var isResponding: Bool { isBusy && stage != nil && conversation?.messages.last?.status == .pending }
    var standaloneError: String? {
        guard let error else { return nil }
        if let last = conversation?.messages.last, !last.isUser, last.status == .failed,
           last.id == errorMessageID, last.notice == error { return nil }
        return error
    }
    var scopeLabel: String {
        if case .meeting(let id) = scope { return meetings.first { $0.id == id }?.title ?? "Unavailable meeting" }
        return "All meetings"
    }
    var availability: String? {
        guard let coordinator else { return nil }
        if coordinator.recording { return "Chat is paused while recording." }
        if !coordinator.foreground { return "Return to Peach to ask a question." }
        if !coordinator.installer.ready.contains("qwen") { return "Finish AI setup to ask Peach." }
        return nil
    }

    init(repository: any MeetingLibraryRepositoryProtocol, service: any MeetingChatService,
         coordinator: MeetingAICoordinator? = nil, isPreview: Bool = false, changed: @escaping () -> Void = {}) {
        self.isPreview = isPreview
        self.repository = repository; self.service = service; self.coordinator = coordinator; self.changed = changed
        var recovered = repository.snapshot.conversations ?? []
        for chat in recovered.indices {
            for message in recovered[chat].messages.indices where recovered[chat].messages[message].status == .pending {
                recovered[chat].messages[message].status = .interrupted
                recovered[chat].messages[message].notice = "Interrupted when Peach closed. Retry to generate a complete answer."
            }
        }
        if recovered != (repository.snapshot.conversations ?? []), !repository.saveConversations(recovered) {
            setError(repository.lastError?.localizedDescription)
        }
        refresh()
        coordinator?.interruptChat = { [weak self] in self?.interrupt() }
        coordinator?.prepareSearch = { [service] meetings in try await service.prepareLibrary(meetings) }
        coordinator?.reconcile()
    }
    func refresh() {
        history = (repository.snapshot.conversations ?? []).sorted { $0.updatedAt > $1.updatedAt }
        let updated = repository.snapshot.meetings
        if meetings != updated {
            indexingTask?.cancel()
            indexingTask = Task { [service] in try? await service.updateLibrary(updated) }
        }
        meetings = updated
        if let sourceSnapshot, sourceSnapshot != meetings.filter({ scope.includes($0.id) }).map(ChatMeetingRevision.init) {
            stop(notice: "Meeting content changed. Retry to use its latest version.")
        }
        if let selectedID, !history.contains(where: { $0.id == selectedID }) { self.selectedID = nil }
    }
    /// Allows callers to finish a library update before disposing of its local files.
    func waitForLibraryUpdate() async { await indexingTask?.value }

    func open(scope: ChatScope) {
        if self.scope != scope { newChat(scope: scope) }
    }
    func newChat(scope: ChatScope? = nil) {
        stop(); selectedID = nil; draft = ""; setError(nil)
        if let scope { self.scope = scope }
    }
    func select(_ conversation: MeetingConversation) {
        stop(); selectedID = conversation.id; scope = conversation.scope; draft = ""; setError(nil)
    }
    @discardableResult func delete(_ id: UUID) -> Bool {
        if selectedID == id { stop() }
        guard persist(history.filter { $0.id != id }) else { return false }
        if selectedID == id { selectedID = nil }
        setError(nil)
        return true
    }
    func dismissStandaloneError() {
        guard standaloneError != nil else { return }
        setError(nil)
    }
    private func setError(_ message: String?, ownedBy messageID: UUID? = nil) {
        error = message
        errorMessageID = messageID
    }
    @discardableResult private func persist(_ chats: [MeetingConversation]) -> Bool {
        guard repository.saveConversations(chats) else {
            setError(repository.lastError?.localizedDescription ?? "Couldn’t save this conversation.")
            return false
        }
        history = chats.sorted { $0.updatedAt > $1.updatedAt }
        changed()
        return true
    }
    private func save(_ chat: MeetingConversation) throws {
        var chats = repository.snapshot.conversations ?? []
        if let index = chats.firstIndex(where: { $0.id == chat.id }) { chats[index] = chat } else { chats.insert(chat, at: 0) }
        guard persist(chats) else { throw AIError.message(error ?? "Couldn’t save this conversation.") }
    }
    func send() {
        let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isBusy else { return }
        guard availability == nil else { setError(availability); return }
        if case .meeting(let id) = scope, !meetings.contains(where: { $0.id == id }) { setError("This meeting is no longer available."); return }
        var chat = conversation ?? MeetingConversation(scope: scope)
        chat.messages.append(ChatMessage(isUser: true, text: question))
        chat.messages.append(ChatMessage(isUser: false, text: "", status: .pending))
        chat.updatedAt = Date()
        do { try save(chat); selectedID = chat.id; draft = ""; start(chat: chat) }
        catch { setError(error.localizedDescription) }
    }
    func retry() {
        guard !isBusy, availability == nil, var chat = conversation,
              let last = chat.messages.last, !last.isUser, [.failed, .interrupted, .pending].contains(last.status) else { return }
        chat.messages[chat.messages.count - 1] = ChatMessage(id: last.id, isUser: false, text: "", status: .pending)
        do { try save(chat); start(chat: chat) } catch { setError(error.localizedDescription) }
    }
    func stop(notice: String = "Answer stopped. Retry to generate a complete answer.") {
        guard task != nil else { return }
        task?.cancel()
        sourceSnapshot = nil
        if let id = selectedID, var chat = (repository.snapshot.conversations ?? []).first(where: { $0.id == id }),
           let last = chat.messages.last, last.status == .pending {
            chat.messages[chat.messages.count - 1].text = pendingText
            chat.messages[chat.messages.count - 1].status = .interrupted
            chat.messages[chat.messages.count - 1].notice = notice
            try? save(chat)
        }
        stage = nil
    }
    func interrupt() {
        if task != nil { stop(notice: "Answer interrupted. Retry when recording has stopped and Peach is open.") }
        else if let coordinator { coordinator.releaseIdleChatResources { [service] in await service.release() } }
        else { Task { await service.release() } }
    }
    func invalidateForRestore() { stop(notice: "Library restored. Start a new question using the restored meetings."); runID = nil; selectedID = nil }
    func sourceState(_ source: ChatSource) -> String? {
        guard let meeting = meetings.first(where: { $0.id == source.meetingID }) else { return "Source unavailable" }
        guard let current = MeetingChatIndex.sources(for: [meeting]).first(where: { $0.id == source.id }) else { return "Source unavailable" }
        return current.revision == source.revision ? nil : "Source changed"
    }
    func currentSource(_ source: ChatSource) -> ChatSource? {
        guard let meeting = meetings.first(where: { $0.id == source.meetingID }) else { return nil }
        return MeetingChatIndex.sources(for: [meeting]).first { $0.id == source.id }
    }
    private func start(chat: MeetingConversation) {
        let token = UUID(); runID = token; setError(nil); stage = "Preparing answer"; pendingText = ""; visibleText = ""; isBusy = true
        task = Task { [weak self] in
            guard let self else { return }
            do {
                if let coordinator { try await coordinator.acquireChat(token) }
                try Task.checkCancellation()
                let selected = repository.snapshot.meetings.filter { chat.scope.includes($0.id) }
                sourceSnapshot = selected.map(ChatMeetingRevision.init)
                let request = ChatRequest(question: chat.messages[chat.messages.count - 2].text,
                    history: Array(chat.messages.dropLast(2)).filter { $0.isUser || ChatCitationValidator.citedSources(in: $0.text, sources: $0.sources).allSatisfy { self.sourceState($0.source) == nil } }, scope: chat.scope, meetings: repository.snapshot.meetings,
                    modelDirectory: try coordinator?.installer.directory("qwen"))
                try await service.respond(request) { [weak self] event in
                    try await self?.receive(event, chatID: chat.id, token: token)
                }
            } catch {
                if !(error is CancellationError) && !Task.isCancelled && runID == token {
                    setError(error.localizedDescription)
                    if var latest = (repository.snapshot.conversations ?? []).first(where: { $0.id == chat.id }), latest.messages.last?.status == .pending {
                        latest.messages[latest.messages.count - 1].text = pendingText
                        latest.messages[latest.messages.count - 1].status = .failed
                        latest.messages[latest.messages.count - 1].notice = error.localizedDescription
                        do {
                            try save(latest)
                            setError(error.localizedDescription, ownedBy: latest.messages.last?.id)
                        } catch {
                            // Saving the failed answer is a separate issue and must stay visible.
                            setError(error.localizedDescription)
                        }
                    }
                }
                if runID == token { stage = nil }
                await service.release()
            }
            sourceSnapshot = nil
            coordinator?.finishChat(token)
            if runID == token || runID == nil { task = nil; isBusy = false; stage = nil; visibleText = "" }
        }
    }
    private func receive(_ event: ChatEvent, chatID: UUID, token: UUID) throws {
        try Task.checkCancellation()
        guard runID == token, var chat = (repository.snapshot.conversations ?? []).first(where: { $0.id == chatID }),
              chat.messages.last?.status == .pending else { throw CancellationError() }
        let index = chat.messages.count - 1
        switch event {
        case .stage(let stage): self.stage = stage
        case .text(let text):
            pendingText = text; visibleText = text
            if Date().timeIntervalSince(lastCheckpoint) >= 1 {
                chat.messages[index].text = text; try save(chat); lastCheckpoint = Date()
            }
        case .complete(let text, let sources, let notice):
            chat.messages[index].text = text; chat.messages[index].sources = sources
            chat.messages[index].notice = notice; chat.messages[index].status = .complete; chat.updatedAt = Date()
            try save(chat)
            stage = nil
        }
    }
}
