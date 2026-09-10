import Foundation
import Observation

@MainActor
@Observable
final class PeachAppViewModel {
    private(set) var library: MeetingLibrarySnapshot
    private(set) var activeRecording: RecordingViewModel? { didSet { aiCoordinator?.recording = activeRecording != nil; activeRecording?.onLimitReached = { [weak self] in if let self, let recording = self.activeRecording { self.finishRecording(recording) } } } }
    var isChatPresented = false
    var isAISetupPresented = false
    var needsAISetup: Bool {
        localFiles != nil && (aiCoordinator == nil || (aiCoordinator?.installer.hasChecked == true && aiCoordinator?.installer.allReady == false))
    }
    private(set) var meetingChat: MeetingChatViewModel?
    private(set) var aiCoordinator: MeetingAICoordinator?
    private(set) var processingPhases: [UUID: MeetingProcessingPhase] = [:]
    private(set) var operationError: String?
    private(set) var undoMessage: String?
    let localStore: LocalLibraryStore?
    let localFiles: LocalFileStore?
    var isAIAvailable: Bool { localStore == nil }
    let router: AppRouter
    let assistantConversation: AssistantConversationViewModel

    @ObservationIgnored private let repository: any MeetingLibraryRepositoryProtocol
    @ObservationIgnored private let processor: any MeetingProcessingProtocol
    @ObservationIgnored private let dateProvider: any DateProviding
    @ObservationIgnored private var processingTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var meetingsNeedingGeneratedTitle: Set<UUID> = []

    @ObservationIgnored private var undoExpiryTask: Task<Void, Never>?
    @ObservationIgnored private var presentedUndoID: UUID?
    @ObservationIgnored private var processingGenerations: [UUID: UUID] = [:]
    @ObservationIgnored private var suspendedProcessing: Set<UUID> = []

    var meetings: [Meeting] { library.meetings }
    var folders: [MeetingFolder] { library.folders }
    var folderContents: [UUID: Set<UUID>] { library.folderContents }
    var pinnedMeetingIDs: Set<UUID> { library.pinnedMeetingIDs }
    var recentlyDeleted: [Meeting] { library.recentlyDeleted }

    init(
        repository: any MeetingLibraryRepositoryProtocol,
        processor: any MeetingProcessingProtocol,
        dateProvider: any DateProviding,
        assistantService: (any MeetingAssistantServiceProtocol)? = nil,
        router: AppRouter? = nil,
        localStore: LocalLibraryStore? = nil,
        localFiles: LocalFileStore? = nil
    ) {
        self.localStore = localStore
        self.localFiles = localFiles
        self.repository = repository
        self.processor = processor
        self.dateProvider = dateProvider
        self.router = router ?? AppRouter()
        library = repository.snapshot
        assistantConversation = AssistantConversationViewModel(
            service: assistantService ?? MockMeetingAssistantService(),
            meetings: repository.snapshot.meetings
        )
        if let localFiles {
            do {
                let installer = try AIModelInstaller(root: localFiles.root)
                aiCoordinator = MeetingAICoordinator(installer: installer, repository: repository, files: localFiles) { [weak self] in self?.refreshLibrary() }
            } catch { operationError = error.localizedDescription }
        }
        if let coordinator = aiCoordinator, let model = coordinator.chatModel, let localFiles {
            let service = LocalMeetingChatService(index: MeetingChatIndex(url: localFiles.root.appendingPathComponent("ChatSearch/search.sqlite"),
                semantic: MeetingSemanticSearch(file: localFiles.root.appendingPathComponent("ChatSearch/semantic-v1.json"), embedder: BundledMeetingEmbedder())), model: model)
            meetingChat = MeetingChatViewModel(repository: repository, service: service, coordinator: coordinator) { [weak self] in self?.refreshLibrary() }
        } else if localStore == nil {
            meetingChat = MeetingChatViewModel(repository: repository, service: PreviewMeetingChatService(), isPreview: true) { [weak self] in self?.refreshLibrary() }
        }
    }

    func openChat(scope: ChatScope = .allMeetings) {
        if localFiles != nil && aiCoordinator?.installer.allReady != true {
            isAISetupPresented = true
            return
        }
        guard let meetingChat else { operationError = "Chat could not start. Reopen Peach and try again."; return }
        meetingChat.open(scope: scope)
        isChatPresented = true
    }

    func retryAIInitialization() {
        guard aiCoordinator == nil, let localFiles else { return }
        do {
            let installer = try AIModelInstaller(root: localFiles.root)
            let coordinator = MeetingAICoordinator(installer: installer, repository: repository, files: localFiles) { [weak self] in self?.refreshLibrary() }
            aiCoordinator = coordinator
            if let model = coordinator.chatModel {
                let service = LocalMeetingChatService(index: MeetingChatIndex(url: localFiles.root.appendingPathComponent("ChatSearch/search.sqlite"),
                    semantic: MeetingSemanticSearch(file: localFiles.root.appendingPathComponent("ChatSearch/semantic-v1.json"), embedder: BundledMeetingEmbedder())), model: model)
                meetingChat = MeetingChatViewModel(repository: repository, service: service, coordinator: coordinator) { [weak self] in self?.refreshLibrary() }
            }
            operationError = nil
        } catch { operationError = error.localizedDescription }
    }

    convenience init(dependencies: AppDependencies, router: AppRouter? = nil) {
        self.init(
            repository: dependencies.repository,
            processor: dependencies.processor,
            dateProvider: dependencies.dateProvider,
            assistantService: dependencies.assistantService,
            router: router,
            localStore: dependencies.localStore,
            localFiles: dependencies.localFiles
        )
    }

    func presentFolders() {
        router.presentFolderDrawer()
    }

    func dismissFolders() {
        router.dismissFolderDrawer()
    }

    func openSearch() {
        router.showSearch()
    }

    func openMeeting(_ id: UUID, replacingPath: Bool = false) {
        router.showMeeting(id: id, replacingPath: replacingPath)
    }

    func openFolder(_ id: UUID, replacingPath: Bool = false) {
        router.showFolder(id: id, replacingPath: replacingPath)
    }

    func openRecording() {
        if activeRecording == nil {
            if let localFiles, let localStore {
                do {
                    let audio = try LocalAudioRecorder(files: localFiles)
                    let recording = RecordingViewModel(startsPaused: true, dateProvider: dateProvider,
                                                       audio: audio, saveDraft: { try localStore.saveDraft($0) })
                    guard recording.checkpoint() else { operationError = recording.errorMessage; return }
                    activeRecording = recording
                    recording.resume()
                } catch { operationError = error.localizedDescription; return }
            } else {
                activeRecording = RecordingViewModel(dateProvider: dateProvider)
            }
        }
        router.showRecording()
    }

    func minimizeRecording() {
        activeRecording?.checkpoint()
        router.dismissRecording()
    }

    func finishRecording(_ session: RecordingViewModel) {
        guard session.id == activeRecording?.id else { return }

        if localStore != nil {
            finishLocalRecording(session)
            return
        }
        let elapsed = session.elapsed(at: dateProvider.now)
        session.pause(at: dateProvider.now)

        let trimmedTitle = session.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedNotes = session.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let needsGeneratedTitle = trimmedTitle.isEmpty || trimmedTitle == "Untitled meeting"
        let meeting = Meeting(
            title: needsGeneratedTitle ? "Untitled meeting" : trimmedTitle,
            date: "JUST NOW",
            duration: Self.meetingDuration(elapsed),
            summary: "The team explored a focused local-first release and agreed to test the complete capture-to-transcript journey.",
            personalNotes: trimmedNotes.isEmpty ? "No manual notes were added during this meeting." : trimmedNotes,
            isPinned: false,
            attachments: session.attachments,
            transcript: MeetingMockData.transcript,
            actionItems: Array(MeetingMockData.actionItems.prefix(3))
        )

        repository.insertMeeting(meeting)
        guard repository.lastError == nil else {
            reportMutationFailure()
            return
        }
        refreshLibrary()
        processingPhases[meeting.id] = .transcribing
        if needsGeneratedTitle {
            meetingsNeedingGeneratedTitle.insert(meeting.id)
        }
        activeRecording = nil
        router.finishRecording(meetingID: meeting.id)
        beginProcessing(meetingID: meeting.id)
    }

    func togglePin(_ id: UUID) {
        refreshLibrary(if: repository.togglePin(id: id))
    }

    func deleteMeeting(_ id: UUID) {
        guard repository.deleteMeeting(id: id) != nil else {
            reportMutationFailure()
            return
        }
        if processingTasks[id] != nil { suspendedProcessing.insert(id) }
        processingGenerations[id] = nil
        processingTasks[id]?.cancel()
        processingTasks[id] = nil
        processingPhases[id] = nil
        refreshLibrary()
    }

    func moveMeeting(_ meetingID: UUID, _ folderID: UUID) {
        refreshLibrary(if: repository.moveMeeting(id: meetingID, to: folderID))
    }

    func removeMeeting(_ meetingID: UUID, from folderID: UUID) {
        refreshLibrary(if: repository.removeMeeting(id: meetingID, from: folderID))
    }

    @discardableResult
    func renameMeeting(_ id: UUID, _ title: String) -> String? {
        guard repository.renameMeeting(id: id, title: title) else { return failureMessage }
        meetingsNeedingGeneratedTitle.remove(id)
        refreshLibrary()
        return nil
    }

    func addAttachment(_ id: UUID) {
        guard let meeting = library.meetings.first(where: { $0.id == id }) else {
            operationError = "This meeting is no longer available."
            return
        }
        let attachment = MeetingAttachment(
            name: "Photo-\(meeting.attachments.count + 1).jpg",
            kind: "IMAGE · MOCK",
            symbol: "photo"
        )
        guard repository.addAttachment(attachment, to: id) else {
            reportMutationFailure()
            return
        }
        refreshLibrary()
    }

    @discardableResult
    func createFolder(_ name: String, detail: String) -> String? {
        guard repository.createFolder(name: name, detail: detail, accent: .beige) != nil else {
            return failureMessage
        }
        refreshLibrary()
        return nil
    }

    @discardableResult
    func renameFolder(_ id: UUID, _ name: String) -> String? {
        guard repository.renameFolder(id: id, name: name) else { return failureMessage }
        refreshLibrary()
        return nil
    }

    func deleteFolder(_ id: UUID) {
        refreshLibrary(if: repository.deleteFolder(id: id))
    }

    func dismissOperationError() {
        operationError = nil
    }

    func undoLastOperation() {
        refreshLibrary(if: repository.undoLastOperation())
    }

    func restoreMeeting(_ id: UUID) {
        refreshLibrary(if: repository.restoreMeeting(id: id))
    }

    func permanentlyDeleteMeeting(_ id: UUID) {
        refreshLibrary(if: repository.permanentlyDeleteMeeting(id: id))
    }

    func refreshRecoveryState() {
        repository.purgeExpiredMeetings()
        if repository.lastError != nil { reportMutationFailure() }
        else { refreshLibrary() }
    }

    func recoverLocalDraft() throws {
        guard let localStore, let localFiles, let draft = try localStore.loadDraft() else { return }
        // A crash after committing a meeting but before clearing its draft must not duplicate it.
        if library.meetings.contains(where: { $0.id == draft.id }) || library.recentlyDeleted.contains(where: { $0.id == draft.id }) {
            try localStore.saveDraft(nil)
            return
        }
        let audio = try LocalAudioRecorder(files: localFiles, existingFiles: draft.audioFileNames)
        activeRecording = RecordingViewModel(id: draft.id, title: draft.title, notes: draft.notes,
            attachments: draft.attachments, accumulatedDuration: audio.duration, startsPaused: true,
            startedAt: draft.startedAt, dateProvider: dateProvider, audio: audio, saveDraft: { try localStore.saveDraft($0) })
        operationError = audio.recoveryWarning ?? "An interrupted recording was recovered as a paused draft. Review it or resume recording."
    }

    private func finishLocalRecording(_ session: RecordingViewModel) {
        guard let localStore else { return }
        session.pause()
        guard session.checkpoint() else { operationError = session.errorMessage; return }
        let draft = session.draft
        if !library.meetings.contains(where: { $0.id == draft.id }) {
            let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
            var meeting = Meeting(id: draft.id, title: title.isEmpty ? "Untitled meeting" : title,
                date: "", duration: "", summary: "", personalNotes: draft.notes, isPinned: false,
                attachments: draft.attachments, transcript: [], actionItems: [])
            meeting.recordedAt = draft.startedAt; meeting.durationSeconds = draft.duration
            meeting.audioFileNames = draft.audioFileNames
            meeting.ai = MeetingAI()
            repository.insertMeeting(meeting)
            guard repository.lastError == nil else { reportMutationFailure(); return }
            refreshLibrary()
        }
        do { try localStore.saveDraft(nil) }
        catch { operationError = "The meeting is saved, but its draft could not be cleared. Tap Finish to retry. \(error.localizedDescription)"; return }
        session.close()
        activeRecording = nil
        router.finishRecording(meetingID: draft.id)
    }
    func discardRecording() {
        guard let session = activeRecording else { return }
        session.pause()
        do {
            try localStore?.saveDraft(nil)
            let names = session.draft.referencedFileNames.subtracting(library.referencedFileNames)
            session.close()
            activeRecording = nil
            router.returnHome()
            try localFiles?.remove(names)
        } catch { operationError = error.localizedDescription }
    }
    func checkpointRecording() { _ = activeRecording?.checkpoint() }

    @discardableResult
    func updateNotes(_ id: UUID, _ notes: String) -> String? {
        guard repository.updateNotes(id: id, notes: notes) else { return failureMessage }
        refreshLibrary()
        return nil
    }
    func acceptAIDraft(_ id: UUID) {
        guard var meeting = library.meetings.first(where: { $0.id == id }), let result = meeting.ai?.pendingResult else { return }
        let previous = meeting
        meeting.summary = result.summary; meeting.actionItems = result.actions
        meeting.ai?.decisions = result.decisions; meeting.ai?.pendingResult = nil
        meeting.ai?.editedSections.subtract(["summary", "actions", "decisions"])
        refreshLibrary(if: repository.commitAI(meeting, expected: previous))
    }

    func updateSection(_ id: UUID, _ edit: MeetingSectionEdit) -> String? {
        guard repository.updateSection(id: id, edit: edit) else {
            reportMutationFailure()
            return operationError
        }
        refreshLibrary()
        return nil
    }
    func toggleActionItem(_ meetingID: UUID, _ itemID: UUID) {
        refreshLibrary(if: repository.toggleActionItem(meetingID: meetingID, itemID: itemID))
    }
    func removeAttachment(_ attachmentID: UUID, from meetingID: UUID) {
        refreshLibrary(if: repository.removeAttachment(id: attachmentID, from: meetingID))
    }
    func importAttachment(_ url: URL, into meetingID: UUID?) async -> String? {
        guard let localFiles else { return "File import is unavailable in previews." }
        let recordingID = activeRecording?.id
        do {
            let name = try await LocalFileOperations.importFile(url, files: localFiles)
            var attachment = MeetingAttachment(name: url.lastPathComponent, kind: url.pathExtension.uppercased(), symbol: "doc")
            attachment.fileName = name
            if let meetingID {
                if !repository.addAttachment(attachment, to: meetingID) {
                    try? localFiles.remove([name]); reportMutationFailure(); return operationError
                }
                refreshLibrary()
            } else if let recording = activeRecording, recording.id == recordingID {
                recording.toggleAttachment(attachment)
                if let error = recording.errorMessage { return error }
            } else { try localFiles.remove([name]); return "The recording has ended. Open a meeting to add this file." }
            return nil
        } catch { operationError = error.localizedDescription; return operationError }
    }
    func reportError(_ error: Error) { operationError = error.localizedDescription }
    func cleanupUnusedFiles() async {
        guard let localFiles else { return }
        let keeping = library.referencedFileNames.union(activeRecording?.draft.referencedFileNames ?? [])
        do { try await LocalFileOperations.cleanup(files: localFiles, keeping: keeping, cutoff: dateProvider.now.addingTimeInterval(-24 * 60 * 60)) }
        catch { operationError = "Some unused files could not be cleaned up. \(error.localizedDescription)" }
    }

    func exportBackup() async throws -> URL {
        guard let localFiles, activeRecording == nil else { throw BackupBusyError() }
        return try await LocalFileOperations.exportBackup(library, files: localFiles)
    }
    func restoreBackup(_ url: URL) async throws {
        guard let localFiles, activeRecording == nil else { throw BackupBusyError() }
        let originalLibrary = library
        let imported = try await LocalFileOperations.prepareBackup(url, files: localFiles)
        guard activeRecording == nil, library == originalLibrary else {
            try? localFiles.remove(imported.importedNames)
            throw BackupBusyError()
        }
        meetingChat?.invalidateForRestore()
        aiCoordinator?.reset()
        guard repository.replaceLibrary(imported.snapshot) else {
            try? localFiles.remove(imported.importedNames)
            throw repository.lastError ?? .storageFailure("Try again.")
        }
        refreshLibrary()
        repository.purgeExpiredMeetings()
        if repository.lastError != nil { reportMutationFailure() }
        else { refreshLibrary() }
        router.returnHome()
    }

    func daysRemainingToRestore(_ id: UUID) -> Int {
        guard let deletedAt = library.deletionMetadata[id]?.deletedAt else { return 0 }
        let remaining = deletedAt.addingTimeInterval(30 * 24 * 60 * 60).timeIntervalSince(dateProvider.now)
        return max(0, Int(ceil(remaining / (24 * 60 * 60))))
    }

    func meetings(in folderID: UUID) -> [Meeting] {
        meetings.filter { folderContents[folderID, default: []].contains($0.id) }
    }

    func meetings(availableFor folderID: UUID) -> [Meeting] {
        meetings.filter { !folderContents[folderID, default: []].contains($0.id) }
    }

    func meeting(id: UUID) -> Meeting? {
        meetings.first { $0.id == id }
    }

    func folder(id: UUID) -> MeetingFolder? {
        folders.first { $0.id == id }
    }

    static func meetingDuration(_ elapsed: TimeInterval) -> String {
        let minutes = max(1, Int((elapsed / 60).rounded(.up)))
        return "\(minutes) MIN"
    }

    func waitForProcessing(meetingID: UUID) async {
        await processingTasks[meetingID]?.value
    }

    private func refreshLibrary() {
        defer { aiCoordinator?.reconcile() }
        let previousFiles = library.referencedFileNames
        library = repository.snapshot
        if let localFiles {
            let draftFiles = activeRecording?.draft.referencedFileNames ?? []
            let removed = previousFiles.subtracting(library.referencedFileNames).subtracting(draftFiles)
            do { try localFiles.remove(removed) }
            catch { operationError = "The library was saved, but some unused files could not be removed. \(error.localizedDescription)" }
        }
        assistantConversation.updateMeetings(library.meetings)
        meetingChat?.refresh()
        updateUndoPresentation()
        let activeIDs = Set(library.meetings.map(\.id))
        let recoverableIDs = activeIDs.union(library.recentlyDeleted.map(\.id))
        meetingsNeedingGeneratedTitle.formIntersection(recoverableIDs)
        suspendedProcessing.formIntersection(recoverableIDs)
        for id in suspendedProcessing.intersection(activeIDs) {
            suspendedProcessing.remove(id)
            processingPhases[id] = .transcribing
            beginProcessing(meetingID: id)
        }
    }

    private var failureMessage: String {
        repository.lastError?.errorDescription ?? "Couldn’t save your changes. Please try again."
    }

    private func reportMutationFailure() {
        let message = failureMessage
        // Retention cleanup can change the snapshot even when the requested action fails.
        refreshLibrary()
        operationError = message
    }

    private func updateUndoPresentation() {
        guard let action = repository.undoAction else {
            undoExpiryTask?.cancel()
            presentedUndoID = nil
            undoMessage = nil
            return
        }
        // Unrelated library refreshes must not restart or redisplay this confirmation.
        guard presentedUndoID != action.id else { return }
        undoExpiryTask?.cancel()
        presentedUndoID = action.id
        undoMessage = action.message
        let delay = min(3, max(0, action.expiresAt.timeIntervalSince(dateProvider.now)))
        undoExpiryTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            undoMessage = nil
        }
    }

    private func refreshLibrary(if mutationSucceeded: Bool) {
        guard mutationSucceeded else {
            reportMutationFailure()
            return
        }
        refreshLibrary()
    }

    private func beginProcessing(meetingID: UUID) {
        processingTasks[meetingID]?.cancel()
        let generation = UUID()
        processingGenerations[meetingID] = generation
        processingTasks[meetingID] = Task { [weak self] in
            guard let self else { return }
            defer {
                if processingGenerations[meetingID] == generation {
                    processingTasks[meetingID] = nil
                    processingGenerations[meetingID] = nil
                }
            }

            do {
                for phase in processor.phases.dropFirst() {
                    try await processor.waitForNextPhase()
                    guard !Task.isCancelled, processingGenerations[meetingID] == generation,
                          library.meetings.contains(where: { $0.id == meetingID }) else { return }
                    processingPhases[meetingID] = phase
                }
                applyGeneratedTitleIfNeeded(to: meetingID)
            } catch {
                return
            }
        }
    }

    private func applyGeneratedTitleIfNeeded(to meetingID: UUID) {
        guard processingPhases[meetingID] == .complete,
              meetingsNeedingGeneratedTitle.remove(meetingID) != nil else { return }
        refreshLibrary(if: repository.renameMeeting(id: meetingID, title: "Product direction working session"))
    }
}
