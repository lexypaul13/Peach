import Foundation
import AVFoundation
import Testing
@testable import Peach

private struct TestTranscriber: MeetingTranscribing {
    var delay = false
    func transcribe(_ url: URL, offset: Double) async throws -> [TranscriptSegment] {
        if delay { try await Task.sleep(for: .seconds(30)) }
        var word = TranscriptSegment(speaker: "Unknown speaker", timestamp: "00:00", text: "Send the draft.")
        word.startSeconds = offset; word.endSeconds = offset + 0.1
        return [word]
    }
}
private struct TestDiarizer: MeetingDiarizing {
    func diarize(_ url: URL, models: URL) async throws -> [SpeakerInterval] { [.init(speaker: "Speaker 1", start: 0, end: 2)] }
}
private actor TestGenerator: MeetingGenerating {
    var shouldFail: Bool
    var delay: Bool
    init(shouldFail: Bool = false, delay: Bool = false) { self.shouldFail = shouldFail; self.delay = delay }
    func release() {}
    func chunks(_ passages: [TranscriptSegment], directory: URL) -> [[TranscriptSegment]] { passages.isEmpty ? [] : [passages] }
    func generate(_ passages: [TranscriptSegment], directory: URL) async throws -> AIGeneratedResult {
        if delay { try await Task.sleep(for: .milliseconds(300)) }
        if shouldFail { throw AIError.message("Test generation failed") }
        return .init(summary: "A draft will be sent.", decisions: [], actions: [], suggestedTitle: "Draft Delivery Planning")
    }
}
@MainActor struct AIQueueTests {
    private func setup(delay: Bool = false, fail: Bool = false, generationDelay: Bool = false, title: String? = nil) throws -> (URL, InMemoryMeetingLibraryRepository, MeetingAICoordinator) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let files = try LocalFileStore(root: root)
        let format = AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1)!
        do {
            let output = try AVAudioFile(forWriting: files.url(for: "test.caf"), settings: format.settings)
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 2400)!
            buffer.frameLength = 2400
            buffer.floatChannelData![0].initialize(repeating: 0, count: 2400)
            try output.write(from: buffer)
        }
        var snapshot = TestFixtures.snapshot()
        snapshot.meetings[0].audioFileNames = ["test.caf"]
        snapshot.meetings[0].durationSeconds = 0.1
        snapshot.meetings[0].ai = MeetingAI()
        if let title { snapshot.meetings[0].title = title }
        let repo = InMemoryMeetingLibraryRepository(snapshot: snapshot)
        let models = ["qwen", "speakers"].map { AIModelManifest(id: $0, repository: "test", revision: "test", files: []) }
        let installer = try AIModelInstaller(root: root, manifests: models, ready: ["speech", "qwen", "speakers"])
        let queue = MeetingAICoordinator(installer: installer, repository: repo, files: files, transcriber: TestTranscriber(delay: delay), diarizer: TestDiarizer(), generator: TestGenerator(shouldFail: fail, delay: generationDelay), changed: {})
        return (root, repo, queue)
    }
    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<300 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Queue did not reach expected state")
    }
    @Test func completesAndKeepsTranscriptIfGenerationFails() async throws {
        let (root, repo, queue) = try setup(fail: true)
        defer { try? FileManager.default.removeItem(at: root) }
        queue.reconcile()
        try await wait { repo.snapshot.meetings[0].ai?.state == .failed }
        #expect(repo.snapshot.meetings[0].transcript.first?.speaker == "Speaker 1")
        #expect(repo.snapshot.meetings[0].ai?.completedAudioSegments == 1)
        #expect(repo.snapshot.meetings[0].ai?.error == "Test generation failed")
    }
    @Test func backgroundPausesAndCancelStaysCancelled() async throws {
        let (root, repo, queue) = try setup(delay: true)
        defer { try? FileManager.default.removeItem(at: root) }
        queue.reconcile()
        try await wait { repo.snapshot.meetings[0].ai?.state == .transcribing }
        queue.foreground = false
        try await wait { repo.snapshot.meetings[0].ai?.state == .paused }
        queue.cancel(repo.snapshot.meetings[0].id)
        queue.foreground = true
        #expect(repo.snapshot.meetings[0].ai?.state == .cancelled)
    }
    @Test func successfulPipelineCommitsGeneratedResult() async throws {
        let (root, repo, queue) = try setup()
        defer { try? FileManager.default.removeItem(at: root) }
        queue.reconcile()
        try await wait { repo.snapshot.meetings[0].ai?.state == .complete }
        #expect(repo.snapshot.meetings[0].summary == "A draft will be sent.")
        #expect(repo.snapshot.meetings[0].ai?.modelRevision == "test")
    }
    @Test func deletionPreventsLateResults() async throws {
        let (root, repo, queue) = try setup(delay: true)
        defer { try? FileManager.default.removeItem(at: root) }
        queue.reconcile()
        try await wait { repo.snapshot.meetings[0].ai?.state == .transcribing }
        let id = repo.snapshot.meetings[0].id
        _ = repo.deleteMeeting(id: id)
        queue.reconcile()
        try await Task.sleep(for: .milliseconds(30))
        #expect(repo.snapshot.meetings.allSatisfy { $0.id != id })
        #expect(repo.snapshot.recentlyDeleted.first?.summary != "A draft will be sent.")
    }
    @Test func namesUntitledMeetingAndPreservesCustomTitle() async throws {
        for title in ["Untitled meeting", "My own title"] {
            let (root, repo, queue) = try setup(title: title)
            defer { try? FileManager.default.removeItem(at: root) }
            queue.reconcile()
            try await wait { repo.snapshot.meetings[0].ai?.state == .complete }
            #expect(repo.snapshot.meetings[0].title == (title == "Untitled meeting" ? "Draft Delivery Planning" : title))
        }
    }
    @Test func renameDuringGenerationSurvivesWithoutFailingJob() async throws {
        let (root, repo, queue) = try setup(generationDelay: true, title: "Untitled meeting")
        defer { try? FileManager.default.removeItem(at: root) }
        queue.reconcile()
        try await wait { repo.snapshot.meetings[0].ai?.state == .generating }
        let id = repo.snapshot.meetings[0].id
        #expect(repo.renameMeeting(id: id, title: "Untitled meeting"))
        try await wait { repo.snapshot.meetings[0].ai?.state == .complete }
        #expect(repo.snapshot.meetings[0].title == "Untitled meeting")
        #expect(repo.snapshot.meetings[0].ai?.editedSections.contains("title") == true)
    }
    @Test func repeatedRetryDoesNotRestartQueuedWork() async throws {
        let (root, repo, queue) = try setup(fail: true)
        defer { try? FileManager.default.removeItem(at: root) }
        queue.reconcile()
        try await wait { repo.snapshot.meetings[0].ai?.state == .failed }
        queue.foreground = false
        let id = repo.snapshot.meetings[0].id
        let savedTranscript = repo.snapshot.meetings[0].transcript
        queue.retry(id)
        let generation = repo.snapshot.meetings[0].ai?.generation
        queue.retry(id)
        #expect(repo.snapshot.meetings[0].ai?.state == .waiting)
        #expect(repo.snapshot.meetings[0].ai?.error == nil)
        #expect(repo.snapshot.meetings[0].ai?.generation == generation)
        #expect(repo.snapshot.meetings[0].transcript == savedTranscript)
    }

    @Test func chatPreemptsProcessingAndRecordingBlocksChat() async throws {
        let (root, repo, queue) = try setup(delay: true)
        defer { try? FileManager.default.removeItem(at: root) }
        queue.reconcile()
        try await wait { repo.snapshot.meetings[0].ai?.state == .transcribing }
        let chat = UUID()
        try await queue.acquireChat(chat)
        #expect(queue.activeID == nil)
        #expect(repo.snapshot.meetings[0].ai?.state == .paused)
        #expect(queue.chatID == chat)
        queue.reconcile()
        #expect(queue.activeID == nil)
        queue.recording = true
        queue.finishChat(chat)
        #expect(queue.activeID == nil)
        await #expect(throws: (any Error).self) { try await queue.acquireChat(UUID()) }
        queue.recording = false
        try await wait { queue.activeID != nil }
        queue.cancel(repo.snapshot.meetings[0].id)
    }

}
