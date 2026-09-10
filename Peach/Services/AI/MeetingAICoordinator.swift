import Foundation
import Observation

@MainActor @Observable final class MeetingAICoordinator {
    let installer: AIModelInstaller
    private(set) var error: String?
    var foreground = true {
        didSet {
            if foreground { memoryPressure = false; failedPreparation = nil }
            else { interruptChat?() }
            reconcile()
        }
    }
    private var memoryPressure = false
    func pauseForMemoryPressure() {
        memoryPressure = true; interruptChat?(); task?.cancel(); preparationTask?.cancel()

    }
    var recording = false { didSet { if recording { interruptChat?() }; reconcile() } }
    @ObservationIgnored private let repository: any MeetingLibraryRepositoryProtocol
    @ObservationIgnored private let files: LocalFileStore
    @ObservationIgnored private let changed: () -> Void
    @ObservationIgnored private let transcriber: any MeetingTranscribing
    @ObservationIgnored private let diarizer: any MeetingDiarizing
    @ObservationIgnored private let generator: any MeetingGenerating
    @ObservationIgnored private var task: Task<Void, Never>?
    private(set) var activeID: UUID?
    @ObservationIgnored private var epoch = UUID()
    private(set) var chatID: UUID?
    @ObservationIgnored var interruptChat: (() -> Void)?
    @ObservationIgnored var prepareSearch: (@Sendable ([Meeting]) async throws -> Void)?
    @ObservationIgnored private var preparationTask: Task<Void, Never>?
    @ObservationIgnored private var idleReleaseTask: Task<Void, Never>?
    @ObservationIgnored private var preparationRevision: [ChatMeetingRevision]?
    @ObservationIgnored private var preparedRevision: [ChatMeetingRevision]?
    @ObservationIgnored private var failedPreparation: [ChatMeetingRevision]?
    var isPreparingSearch: Bool { preparationTask != nil }
    var chatModel: LocalMeetingGenerator? { generator as? LocalMeetingGenerator }

    /// A single lease serializes chat and automatic processing. Recording always preempts both.
    func acquireChat(_ id: UUID) async throws {
        guard chatID == nil else { throw AIError.message("Another answer is still stopping. Try again shortly.") }
        guard foreground, !recording else { throw AIError.message("Chat is available when Peach is open and recording has stopped.") }
        guard installer.ready.contains("qwen") else { throw AIError.message("Finish AI setup before asking Peach.") }
        memoryPressure = false
        chatID = id
        task?.cancel()
        preparationTask?.cancel()
        await task?.value
        await preparationTask?.value
        await idleReleaseTask?.value
        do {
            try Task.checkCancellation()
            guard foreground, !recording, chatID == id else { throw CancellationError() }
        } catch { finishChat(id); throw error }
    }
    func finishChat(_ id: UUID) {
        guard chatID == id else { return }
        chatID = nil
        reconcile()
    }
    /// Even idle cleanup owns the resource barrier: a quick foreground transition
    /// must not let an old cleanup release a newly loaded model or embedding engine.
    func releaseIdleChatResources(_ release: @escaping @Sendable () async -> Void) {
        guard chatID == nil, task == nil, preparationTask == nil, idleReleaseTask == nil else { return }
        idleReleaseTask = Task { [weak self] in
            await release()
            guard let self else { return }
            idleReleaseTask = nil
            if foreground && !recording { reconcile() }
        }
    }

    init(installer: AIModelInstaller, repository: any MeetingLibraryRepositoryProtocol, files: LocalFileStore,
         transcriber: any MeetingTranscribing = AppleMeetingTranscriber(), diarizer: any MeetingDiarizing = FluidMeetingDiarizer(), generator: any MeetingGenerating = LocalMeetingGenerator(), changed: @escaping () -> Void) {
        self.installer = installer; self.repository = repository; self.files = files; self.changed = changed
        self.transcriber = transcriber; self.diarizer = diarizer; self.generator = generator
        installer.onReady = { [weak self] in self?.reconcile() }
    }
    func reset() {
        epoch = UUID(); interruptChat?(); task?.cancel(); preparationTask?.cancel()
        preparedRevision = nil; failedPreparation = nil
    }
    func retry(_ id: UUID) {
        if let state = current(id)?.ai?.state,
           ![.failed, .cancelled, .paused, .complete].contains(state), error == nil { return }
        error = nil; memoryPressure = false
        guard var meeting = current(id) else { return }
        let previous = meeting
        var ai = meeting.ai ?? MeetingAI()
        if meeting.ai == nil {
            if !meeting.summary.isEmpty { ai.editedSections.insert("summary") }
            if !meeting.actionItems.isEmpty { ai.editedSections.insert("actions") }
            if !meeting.transcript.isEmpty { ai.editedSections.insert("transcript") }
        }
        if ai.state == .complete { ai.chunks = [] }
        ai.state = .waiting; ai.error = nil; ai.generation = UUID()
        meeting.ai = ai
        if repository.commitAI(meeting, expected: previous) { changed(); reconcile() }
        else { error = repository.lastError?.localizedDescription }
    }
    func cancel(_ id: UUID) {
        if activeID == id { task?.cancel() }
        guard var meeting = current(id), var ai = meeting.ai else { return }
        let previous = meeting
        ai.state = .cancelled; ai.generation = UUID(); meeting.ai = ai
        if repository.commitAI(meeting, expected: previous) { changed() }
    }
    func reconcile() {
        if !foreground || recording || memoryPressure {
            task?.cancel(); preparationTask?.cancel(); return
        }
        if !installer.allReady || (activeID != nil && current(activeID!) == nil) { task?.cancel() }
        if let preparationRevision, preparationRevision != repository.snapshot.meetings.map(ChatMeetingRevision.init) {
            preparationTask?.cancel()
        }
        guard chatID == nil, task == nil, idleReleaseTask == nil else { return }
        let meeting = repository.snapshot.meetings.first(where: {
            guard let state = $0.ai?.state else { return false }
            return ![.complete, .failed, .cancelled].contains(state) && !$0.audioFileNames.isEmpty
        })
        guard installer.allReady, error == nil, let meeting else {
            scheduleSearchPreparation()
            return
        }
        preparationTask?.cancel()
        activeID = meeting.id
        let runEpoch = epoch
        task = Task { [weak self] in
            guard let self else { return }
            // A recording may finish while idle indexing is still releasing MiniLM.
            await preparationTask?.value
            if !Task.isCancelled && epoch == runEpoch {
                await generator.release()
                await run(meeting, epoch: runEpoch)
            }
            await generator.release()
            task = nil; activeID = nil
            if foreground && !recording { reconcile() }
        }
    }
    private func scheduleSearchPreparation() {
        guard preparationTask == nil, installer.ready.contains("qwen"), let prepareSearch else { return }
        let meetings = repository.snapshot.meetings
        let revision = meetings.map(ChatMeetingRevision.init)
        guard revision != preparedRevision, revision != failedPreparation else { return }
        preparationRevision = revision
        let runEpoch = epoch
        preparationTask = Task(priority: .utility) { [weak self] in
            guard let self else { return }
            do {
                try Task.checkCancellation()
                try await prepareSearch(meetings)
                try Task.checkCancellation()
                if epoch == runEpoch { preparedRevision = revision }
            } catch {
                // Search can still use FTS or retry missing vectors on demand. Don't
                // repeatedly retry a broken derived index while the app is idle.
                if !Task.isCancelled && epoch == runEpoch { failedPreparation = revision }
            }
            preparationTask = nil; preparationRevision = nil
            if foreground && !recording { reconcile() }
        }
    }
    func waitForSearchPreparation() async { await preparationTask?.value }
    private func current(_ id: UUID) -> Meeting? { repository.snapshot.meetings.first { $0.id == id } }
    private func commit(_ meeting: inout Meeting, previous: Meeting, epoch runEpoch: UUID) throws {
        try Task.checkCancellation()
        // Permit a concurrent title edit only; other source edits still invalidate this unit.
        var expected = previous
        if let latest = current(meeting.id), latest.ai?.editedSections.contains("title") == true {
            expected.title = latest.title
            expected.ai?.editedSections.insert("title")
            meeting.title = latest.title
            meeting.ai?.editedSections.insert("title")
        }
        guard epoch == runEpoch, repository.commitAI(meeting, expected: expected) else {
            throw AIError.message("The meeting changed during processing. Retry to use its latest content.")
        }
        changed()
    }
    private func run(_ initial: Meeting, epoch runEpoch: UUID) async {
        var meeting = initial
        let workspace = FileManager.default.temporaryDirectory.appendingPathComponent("peach-ai-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: workspace) }
        do {
            guard (meeting.durationSeconds ?? 0) <= 3600.5 else { throw AIError.message("V1 AI supports recordings up to one hour. You can still play this recording.") }
            try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
            let recordings = try meeting.audioFileNames.map { try files.existingURL(for: $0) }
            let joined = workspace.appendingPathComponent("meeting.caf")
            _ = try await MeetingAudioTimeline.join(recordings, destination: joined)
            let (urls, offsets) = try await MeetingAudioTimeline.transcriptionChunks(joined, directory: workspace)
            var ai = meeting.ai ?? MeetingAI()
            while ai.completedAudioSegments < urls.count {
                var previous = meeting
                ai.state = .transcribing; ai.error = nil; meeting.ai = ai
                try commit(&meeting, previous: previous, epoch: runEpoch)
                let index = ai.completedAudioSegments
                let words = try await transcriber.transcribe(urls[index], offset: offsets[index])
                previous = meeting
                // Neighboring chunks include one second of audio context; assign each word once by midpoint.
                ai.rawTranscript += words.filter {
                    let midpoint = (($0.startSeconds ?? 0) + ($0.endSeconds ?? 0)) / 2
                    return midpoint >= Double(index) * 300 && midpoint < Double(index + 1) * 300
                }; ai.completedAudioSegments += 1
                ai.progress = Double(ai.completedAudioSegments) / Double(urls.count)
                if !ai.editedSections.contains("transcript") { meeting.transcript = TranscriptAlignment.passages(ai.rawTranscript) }
                meeting.ai = ai
                try commit(&meeting, previous: previous, epoch: runEpoch)
            }
            if ai.alignedTranscript == nil {
                var previous = meeting
                ai.state = .diarizing; ai.progress = 0; meeting.ai = ai
                try commit(&meeting, previous: previous, epoch: runEpoch)
                let speakers = ai.rawTranscript.isEmpty ? [] : try await diarizer.diarize(joined, models: installer.directory("speakers"))
                previous = meeting
                ai.alignedTranscript = TranscriptAlignment.passages(TranscriptAlignment.align(ai.rawTranscript, speakers: speakers))
                if !ai.editedSections.contains("transcript") { meeting.transcript = ai.alignedTranscript ?? [] }
                meeting.ai = ai
                try commit(&meeting, previous: previous, epoch: runEpoch)
            }
            let beforeGeneration = meeting
            ai.state = .generating; ai.progress = 0; meeting.ai = ai
            try commit(&meeting, previous: beforeGeneration, epoch: runEpoch)
            let directory = try installer.directory("qwen")
            let chunks = try await generator.chunks(meeting.transcript, directory: directory)
            while ai.chunks.count < chunks.count {
                var previous = meeting
                ai.state = .generating; ai.progress = Double(ai.chunks.count) / Double(max(1, chunks.count)); meeting.ai = ai
                try commit(&meeting, previous: previous, epoch: runEpoch)
                let result = try await generator.generate(chunks[ai.chunks.count], directory: directory)
                previous = meeting
                ai.chunks.append(result); meeting.ai = ai
                try commit(&meeting, previous: previous, epoch: runEpoch)
            }
            let previous = meeting
            let result = AIGeneratedResult(summary: ai.chunks.map(\.summary).filter { !$0.isEmpty }.joined(separator: "\n\n"), decisions: ai.chunks.flatMap(\.decisions), actions: ai.chunks.flatMap(\.actions), suggestedTitle: ai.chunks.compactMap { AIGeneratedResult.normalizedTitle($0.suggestedTitle) }.first)
            if ai.editedSections.contains("summary") || ai.editedSections.contains("actions") || ai.editedSections.contains("decisions") { ai.pendingResult = result }
            if !ai.editedSections.contains("summary") { meeting.summary = result.summary }
            if !ai.editedSections.contains("actions") { meeting.actionItems = result.actions }
            if !ai.editedSections.contains("decisions") { ai.decisions = result.decisions }
            if !ai.editedSections.contains("title"),
               meeting.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || meeting.title == "Untitled meeting",
               let title = result.suggestedTitle { meeting.title = title }
            ai.state = .complete; ai.progress = 1; ai.modelRevision = installer.qwenRevision
            meeting.ai = ai
            try commit(&meeting, previous: previous, epoch: runEpoch)
        } catch {
            guard epoch == runEpoch, var latest = current(initial.id), latest.ai?.generation == initial.ai?.generation, latest.ai?.state != .cancelled else { return }
            let previous = latest
            latest.ai?.state = Task.isCancelled ? .paused : .failed
            latest.ai?.error = Task.isCancelled ? nil : error.localizedDescription
            if repository.commitAI(latest, expected: previous) { changed() }
            else { self.error = repository.lastError?.localizedDescription }
        }
    }
}
