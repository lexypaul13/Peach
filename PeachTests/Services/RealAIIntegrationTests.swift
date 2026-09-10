import AVFoundation
import Foundation
import MLX
import Testing
@testable import Peach

// Opt-in hardware smoke test: build with PEACH_AI_SMOKE and select this suite explicitly.
// Uses synthesized speech, never microphone input or a user's recordings.
@Suite(.serialized)
@MainActor struct RealAIIntegrationTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PEACH_VERIFY_INSTALLED_AI"] == "1"), .timeLimit(.minutes(2)))
    func installedSetupReadinessWithoutDownloading() async throws {
        let files = try LocalFileStore.live()
        let installer = try AIModelInstaller(root: files.root)
        await installer.check()
        #expect(installer.unavailableReason == nil)
        #expect(installer.error == nil)
        #expect(installer.canContinue)
        #expect(installer.ready == ["speech", "speakers", "qwen"])
        print("Verified local setup: \(installer.totalBytes) model bytes; English speech installed; no downloads requested.")
    }

    #if PEACH_AI_SMOKE
    @Test(.timeLimit(.minutes(5))) func realModelHandlesDifferentTranscriptShapes() async throws {
        let files = try LocalFileStore.live()
        let installer = try AIModelInstaller(root: files.root)
        await installer.check()
        guard installer.allReady else { throw AIError.message("Install the models before this generation-only test.") }
        let generator = LocalMeetingGenerator()
        let examples = [
            ["Hello. I am testing the microphone. One, two, three. There are no tasks for anyone."],
            ["Alex will send the revised design on Monday.", "We decided to keep the launch on Friday.", "Sam will check the accessibility issues. No deadline was agreed for that check."],
            ["The error message says: \"unexpected token { in JSON}\". We discussed it but have not chosen a fix.", "Please do not turn every comment into an action item. This was just a conversation about our test."]
        ]
        for example in examples {
            let passages = example.enumerated().map { TranscriptSegment(speaker: "Speaker \($0.offset + 1)", timestamp: "00:00", text: $0.element) }
            let result = try await generator.generate(passages, directory: installer.directory("qwen"))
            #expect(!result.summary.isEmpty)
            #expect(result.suggestedTitle != nil)
            #expect(result.actions.allSatisfy { Set($0.sourceIDs ?? []).isSubset(of: Set(passages.map(\.id))) })
        }
        await generator.release()
    }
    @Test(.timeLimit(.minutes(5))) func realLocalChatUsesEvidenceAndReportsMemory() async throws {
        let files = try LocalFileStore.live()
        let installer = try AIModelInstaller(root: files.root)
        await installer.check()
        guard installer.ready.contains("qwen") else { throw AIError.message("Install Qwen before running the chat device test.") }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var meeting = TestFixtures.meeting(id: UUID(), title: "Cobalt launch review")
        meeting.summary = "The cobalt launch was postponed to Friday. Alex will send the revised plan."
        meeting.personalNotes = "The client prefers a smaller launch. No budget was agreed."
        meeting.transcript = [.init(speaker: "Alex", timestamp: "00:00", text: "We decided to postpone cobalt until Friday. I will send the revised plan.")]
        let model = LocalMeetingGenerator()
        let service = LocalMeetingChatService(index: MeetingChatIndex(url: root.appendingPathComponent("search.sqlite")), model: model)
        for question in ["When is the cobalt launch?", "What does the client prefer?", "Was a budget agreed?"] {
            let output = ChatOutputProbe()
            let start = Date()
            try await service.respond(.init(question: question, history: [], scope: .meeting(meeting.id), meetings: [meeting], modelDirectory: installer.directory("qwen"))) { event in
                await output.receive(event)
            }
            let result = await output.result
            #expect(result != nil)
            #expect(result?.sources.isEmpty == false)
            #expect(result?.sources.allSatisfy { $0.meetingID == meeting.id } == true)
            print("Real chat: seconds \(Date().timeIntervalSince(start)); MLX peak bytes \(Memory.peakMemory)")
        }
        await service.release()
    }
    @Test(.timeLimit(.minutes(15))) func installedModelsProcessSyntheticMeeting() async throws {
        let files = try LocalFileStore.live()
        let installer = try AIModelInstaller(root: files.root)
        await installer.check()
        if !installer.allReady {
            installer.install()
            while installer.busy { try await Task.sleep(for: .milliseconds(250)) }
        }
        #expect(installer.error == nil)
        guard installer.allReady else { throw AIError.message(installer.error ?? "Models not ready") }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("AI-smoke-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("sample.caf")
        let speech = SyntheticMeetingWriter()
        try await speech.write(to: url)
        let words = try await AppleMeetingTranscriber().transcribe(url, offset: 0)
        #expect(!words.isEmpty)
        let speakers = try await FluidMeetingDiarizer().diarize(url, models: installer.directory("speakers"))
        #expect(!speakers.isEmpty)
        let passages = TranscriptAlignment.passages(TranscriptAlignment.align(words, speakers: speakers))
        let generator = LocalMeetingGenerator()
        let start = Date()
        let result = try await generator.generate(passages, directory: installer.directory("qwen"))
        await generator.release()
        #expect(!result.summary.isEmpty)
        print("Real AI smoke passed. Passages: \(passages.count); speakers: \(Set(speakers.map(\.speaker)).count); generation seconds: \(Date().timeIntervalSince(start))")
    }
    #endif
}

#if PEACH_AI_SMOKE
@MainActor private final class SyntheticMeetingWriter {
    private let synthesizer = AVSpeechSynthesizer()
    func write(to url: URL) async throws {
        let utterance = AVSpeechUtterance(string: "We agreed to send the design draft on Monday. Alex will send the draft. The launch date is still undecided. We will review the feedback at our next meeting.")
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        let sink = SpeechFileSink(url: url)
        try await withCheckedThrowingContinuation { continuation in
            sink.continuation = continuation
            synthesizer.write(utterance) { buffer in sink.receive(buffer) }
        }
    }
}
// AVSpeechSynthesizer invokes its write callback sequentially. A lock also protects completion/error state.
private final class SpeechFileSink: @unchecked Sendable {
    let url: URL
    private let lock = NSLock()
    var continuation: CheckedContinuation<Void, Error>?
    private var output: AVAudioFile?
    init(url: URL) { self.url = url }
    func receive(_ buffer: AVAudioBuffer) {
        lock.lock(); defer { lock.unlock() }
        guard let continuation else { return }
        guard let pcm = buffer as? AVAudioPCMBuffer else { return }
        do {
            if pcm.frameLength == 0 { output = nil; self.continuation = nil; continuation.resume(); return }
            if output == nil { output = try AVAudioFile(forWriting: url, settings: pcm.format.settings) }
            try output?.write(from: pcm)
        } catch { self.continuation = nil; continuation.resume(throwing: error) }
    }
}
#endif

#if PEACH_AI_SMOKE
private actor ChatOutputProbe {
    var result: ChatMessage?
    func receive(_ event: ChatEvent) {
        if case .complete(let text, let sources, let notice) = event {
            result = ChatMessage(isUser: false, text: text, sources: sources, notice: notice)
        }
    }
}
#endif
