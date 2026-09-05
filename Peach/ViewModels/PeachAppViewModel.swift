import Foundation
import Observation

@MainActor
@Observable
final class PeachAppViewModel {
    private(set) var library: MeetingLibrarySnapshot
    private(set) var activeRecording: RecordingViewModel?
    private(set) var processingPhases: [UUID: MeetingProcessingPhase] = [:]
    private(set) var operationError: String?
    private(set) var undoMessage: String?
    let router: AppRouter
    let assistantConversation: AssistantConversationViewModel

    @ObservationIgnored private let repository: any MeetingLibraryRepositoryProtocol
    @ObservationIgnored private let processor: any MeetingProcessingProtocol
    @ObservationIgnored private let dateProvider: any DateProviding
    @ObservationIgnored private var processingTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var meetingsNeedingGeneratedTitle: Set<UUID> = []

    @ObservationIgnored private var undoExpiryTask: Task<Void, Never>?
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
        router: AppRouter? = nil
    ) {
        self.repository = repository
        self.processor = processor
        self.dateProvider = dateProvider
        self.router = router ?? AppRouter()
        library = repository.snapshot
        assistantConversation = AssistantConversationViewModel(
            service: assistantService ?? MockMeetingAssistantService(),
            meetings: repository.snapshot.meetings
        )
    }

    convenience init(dependencies: AppDependencies? = nil, router: AppRouter? = nil) {
        let dependencies = dependencies ?? .live()
        self.init(
            repository: dependencies.repository,
            processor: dependencies.processor,
            dateProvider: dependencies.dateProvider,
            assistantService: dependencies.assistantService,
            router: router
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
            activeRecording = RecordingViewModel(dateProvider: dateProvider)
        }
        router.showRecording()
    }

    func minimizeRecording() {
        router.returnHome()
    }

    func finishRecording(_ session: RecordingViewModel) {
        guard session.id == activeRecording?.id else { return }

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
        router.showMeeting(id: meeting.id, replacingPath: true)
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
        refreshLibrary()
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
        library = repository.snapshot
        assistantConversation.updateMeetings(library.meetings)
        operationError = nil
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
        undoExpiryTask?.cancel()
        guard let action = repository.undoAction else {
            undoMessage = nil
            return
        }
        undoMessage = action.message
        let delay = max(0, action.expiresAt.timeIntervalSince(dateProvider.now))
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
