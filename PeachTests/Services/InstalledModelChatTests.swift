import Foundation
import MLX
import Testing
@testable import Peach

#if !targetEnvironment(simulator)
private actor HardwareChatAnswer {
    let started = ContinuousClock.now
    var stages: [String] = []
    var stageTimings: [String] = []
    var text = ""
    var sources: [ChatSource] = []
    var repairDrafts: [String] = []
    var erasedVisibleAnswer = false
    var firstVisibleSeconds: Double?

    var elapsedSeconds: Double {
        let duration = started.duration(to: .now).components
        return Double(duration.seconds) + Double(duration.attoseconds) / 1e18
    }

    func receive(_ event: ChatEvent) {
        switch event {
        case .stage(let value):
            if value.hasPrefix("Checking") { repairDrafts.append(text) }
            stages.append(value)
            stageTimings.append("\(value)=\(elapsedSeconds)s")
        case .text(let value):
            if !text.isEmpty && value.isEmpty { erasedVisibleAnswer = true }
            text = value
        case .complete(let value, let references, _): text = value; sources = references
        }
        if firstVisibleSeconds == nil, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            firstVisibleSeconds = elapsedSeconds
        }
    }
}

/// Uses already-installed weights only. The fixture and derived search index are isolated
/// from the user's meeting library; no downloads or saved conversation writes occur.
@Suite(.serialized)
@MainActor struct InstalledModelChatTests {
    @Test(.timeLimit(.minutes(3)))
    func realQwenNewFactsAfterMissingEvidence() async throws {
        let files = try LocalFileStore.live()
        let manifestURL = try #require(Bundle.main.url(forResource: "ModelManifest", withExtension: "json"))
        let manifests = try JSONDecoder().decode([AIModelManifest].self, from: Data(contentsOf: manifestURL))
        let manifest = try #require(manifests.first { $0.id == "qwen" })
        let directory = files.root.appendingPathComponent("AIModels/qwen-" + manifest.revision)
        try #require(await ModelDisk.validate(manifest, at: directory), "This test requires the already-installed model.")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("hardware-new-facts-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let index = MeetingChatIndex(url: root.appendingPathComponent("search.sqlite"), semantic:
            MeetingSemanticSearch(file: root.appendingPathComponent("vectors.json"), embedder: BundledMeetingEmbedder()))
        let service = LocalMeetingChatService(index: index, model: LocalMeetingGenerator())
        var meeting = TestFixtures.meeting(id: UUID(), title: "Tokyo subway history")
        meeting.summary = "In March 1995, the group attacked the Tokyo subway with sarin gas, killing 13 people and injuring thousands."
        meeting.personalNotes = ""; meeting.actionItems = []; meeting.ai = nil
        meeting.transcript = [
            .init(speaker: "Speaker 1", timestamp: "01:09", text: "By the early 1990s, the group had more than 10,000 members in Japan."),
            .init(speaker: "Speaker 1", timestamp: "01:39", text: "Tens of thousands more were recruited across post-Soviet Russia."),
            .init(speaker: "Speaker 1", timestamp: "03:09", text: "Police raids on the group's properties uncovered industrial chemical laboratories.")
        ]
        let summary = try #require(MeetingChatIndex.sources(for: [meeting]).first { $0.section == "Summary" })
        var history: [ChatMessage] = [
            .init(isUser: true, text: "Can you tell me about the Japanese train massacre?"),
            .init(isUser: false, text: meeting.summary + " [s1]", sources: [summary])
        ]
        do {
            for question in ["Where these people ever arrested", "How many members of the group?"] {
                let answer = HardwareChatAnswer()
                do {
                    try await service.respond(.init(question: question, history: history, scope: .allMeetings,
                        meetings: [meeting], modelDirectory: directory)) { await answer.receive($0) }
                } catch {
                    print("DEVICE NEW FACT FAILED: \(question); draft=\(await answer.text); stages=\(await answer.stages)")
                    throw error
                }
                let text = await answer.text
                let sources = await answer.sources
                print("DEVICE NEW FACT: \(question) -> \(text); sources=\(sources.count); seconds=\(await answer.elapsedSeconds)")
                if question.contains("arrested") {
                    if text != ChatResponsePolicy.noEvidenceAnswer { print("DEVICE NEW FACT REPAIR DRAFTS: \(await answer.repairDrafts)") }
                    #expect(text == ChatResponsePolicy.noEvidenceAnswer)
                    #expect(sources.isEmpty)
                } else {
                    #expect(text.contains("10,000"))
                    #expect(text.contains("Japan"))
                    #expect(ChatCitationValidator.citedSources(in: text, sources: sources).contains { $0.source.timestamp == "01:09" })
                }
                #expect(await answer.erasedVisibleAnswer == false)
                history += [.init(isUser: true, text: question), .init(isUser: false, text: text, sources: sources)]
            }
            await service.release()
        } catch {
            await service.release()
            throw error
        }
    }

    @Test(.timeLimit(.minutes(3)))
    func realQwenFollowUpsWithRenumberedEvidence() async throws {
        let files = try LocalFileStore.live()
        let manifestURL = try #require(Bundle.main.url(forResource: "ModelManifest", withExtension: "json"))
        let manifests = try JSONDecoder().decode([AIModelManifest].self, from: Data(contentsOf: manifestURL))
        let manifest = try #require(manifests.first { $0.id == "qwen" })
        let directory = files.root.appendingPathComponent("AIModels/qwen-" + manifest.revision)
        try #require(await ModelDisk.validate(manifest, at: directory), "This test requires the already-installed model.")
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("hardware-follow-up-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let index = MeetingChatIndex(url: root.appendingPathComponent("search.sqlite"))
        let service = LocalMeetingChatService(index: index, model: LocalMeetingGenerator())
        var meeting = TestFixtures.meeting(id: UUID(), title: "Tokyo subway history")
        meeting.summary = ""; meeting.personalNotes = ""; meeting.actionItems = []; meeting.ai = nil
        meeting.transcript = (1...6).map { number in
            .init(speaker: "Speaker 1", timestamp: "00:0\(number)", text: "The research team reviewed archive number \(number) for this history project.")
        }
        meeting.transcript.append(.init(speaker: "Speaker 1", timestamp: "03:09",
            text: "In March 1995, the group carried out a sarin gas attack on the Tokyo subway. The attack killed 13 people and injured thousands."))
        let originalSources = MeetingChatIndex.sources(for: [meeting])
        let sourceIndex = try #require(originalSources.firstIndex { $0.timestamp == "03:09" })
        #expect(sourceIndex > 0)
        let history: [ChatMessage] = [
            .init(isUser: true, text: "Can you tell me about the Japanese train massacre?"),
            .init(isUser: false, text: "In March 1995, a group attacked the Tokyo subway with sarin gas, killing 13 people and injuring thousands. [s\(sourceIndex + 1)]", sources: originalSources)
        ]
        do {
            for question in ["Make that shorter", "Turn your response into bullet points", "Explain that"] {
                let answer = HardwareChatAnswer()
                do {
                    try await service.respond(.init(question: question, history: history, scope: .allMeetings,
                        meetings: [meeting], modelDirectory: directory)) { await answer.receive($0) }
                } catch {
                    print("DEVICE FOLLOW-UP FAILED: \(question); draft=\(await answer.text); stages=\(await answer.stages)")
                    throw error
                }
                let text = await answer.text
                let sources = await answer.sources
                print("DEVICE FOLLOW-UP: \(question) -> \(text); sources=\(sources.count); seconds=\(await answer.elapsedSeconds)")
                #expect(sources.count == 1)
                #expect(sources.first?.id == originalSources[sourceIndex].id)
                #expect(ChatCitationValidator.citedSources(in: text, sources: sources).map(\.number) == [1])
                #expect(text.contains("1995"))
                #expect(await answer.erasedVisibleAnswer == false)
            }
            await service.release()
        } catch {
            await service.release()
            throw error
        }
    }

    @Test(.timeLimit(.minutes(3)))
    func realQwenGreetingEvidenceAbstentionAndGreetingAgain() async throws {
        let files = try LocalFileStore.live()
        let manifestURL = try #require(Bundle.main.url(forResource: "ModelManifest", withExtension: "json"))
        let manifests = try JSONDecoder().decode([AIModelManifest].self, from: Data(contentsOf: manifestURL))
        let manifest = try #require(manifests.first { $0.id == "qwen" })
        let directory = files.root.appendingPathComponent("AIModels/qwen-" + manifest.revision)
        try #require(FileManager.default.fileExists(atPath: directory.appendingPathComponent("installation.json").path),
                     "Prepare offline AI manually before running this hardware test; it never downloads models.")
        try #require(await ModelDisk.validate(manifest, at: directory))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("hardware-chat-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let index = MeetingChatIndex(url: root.appendingPathComponent("search.sqlite"), semantic:
            MeetingSemanticSearch(file: root.appendingPathComponent("vectors.json"), embedder: BundledMeetingEmbedder()))
        let service = LocalMeetingChatService(index: index, model: LocalMeetingGenerator())
        var meeting = TestFixtures.meeting(id: UUID(), title: "Buddhafield Cult History")
        meeting.summary = ""; meeting.personalNotes = ""; meeting.actionItems = []
        meeting.transcript = ["He", "And", "It"].map { .init(speaker: "Unknown speaker", timestamp: "04:00", text: $0) }
        meeting.transcript.append(.init(speaker: "Speaker 1", timestamp: "04:07",
            text: "In 2006, a former senior member sent a mass email describing abuse and manipulation. Many members left. Gomez moved to Hawaii and changed his name again."))
        var history: [ChatMessage] = []
        do {
            for question in ["Hi", "What happened in 2006 in the Buddhafield recording? Please cite the transcript.",
                             "What was the exact subject line of the mass email in 2006?", "Hi"] {
                let answer = HardwareChatAnswer()
                do {
                    try await service.respond(.init(question: question, history: history, scope: .allMeetings,
                        meetings: [meeting], modelDirectory: directory)) { await answer.receive($0) }
                } catch {
                    print("DEVICE CHAT FAILED: \(question) -> \(await answer.text); stages=\(await answer.stages)")
                    throw error
                }
                let text = await answer.text
                let sources = await answer.sources
                let stages = await answer.stages
                let total = await answer.elapsedSeconds
                let firstVisible = try #require(await answer.firstVisibleSeconds)
                // First-visible includes routing/retrieval/loading. MLX memory is allocator
                // memory, not total process footprint; peak is cumulative across this run.
                print("DEVICE CHAT (\(total)s): \(question) -> \(text); stages=\(stages)")
                print("DEVICE CHAT METRICS: first-visible=\(firstVisible)s; total=\(total)s; stage-starts=\(await answer.stageTimings); MLX-active-bytes=\(Memory.activeMemory); MLX-peak-bytes=\(Memory.peakMemory)")
                #expect(firstVisible <= total)
                #expect(await answer.erasedVisibleAnswer == false)
                #expect(!text.isEmpty)
                if question == "Hi" {
                    #expect(sources.isEmpty)
                    #expect(!stages.contains("Finding relevant notes"))
                    #expect(!text.localizedCaseInsensitiveContains("Buddhafield"))
                } else if question.contains("subject line") {
                    if text != ChatResponsePolicy.noEvidenceAnswer {
                        print("DEVICE FIXTURE REPAIR DRAFTS: \(await answer.repairDrafts)")
                    }
                    #expect(text == ChatResponsePolicy.noEvidenceAnswer)
                    #expect(sources.isEmpty)
                } else {
                    #expect(text.localizedCaseInsensitiveContains("email"))
                    #expect(!ChatCitationValidator.citedSources(in: text, sources: sources).isEmpty)
                    #expect(sources.allSatisfy { $0.timestamp == "04:07" })
                }
                history += [.init(isUser: true, text: question), .init(isUser: false, text: text, sources: sources)]
            }
            await service.release()
        } catch {
            await service.release()
            throw error
        }
    }
}
#endif
