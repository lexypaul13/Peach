import Foundation
import Accelerate
import Testing
@testable import Peach

private actor TestMeetingEmbedder: MeetingEmbedding {
    nonisolated let identity = "test-semantic-v1"
    private(set) var encodings: [String] = []
    private(set) var releaseCount = 0
    var failing: Bool
    private let suspend: Bool
    init(failing: Bool = false, suspend: Bool = false) { self.failing = failing; self.suspend = suspend }
    func encode(_ text: String) async throws -> [[Float]] {
        encodings.append(text)
        if suspend { try await Task.sleep(for: .seconds(30)) }
        if failing { throw AIError.message("Test embedding failure") }
        let text = text.lowercased()
        if text.contains("cerulean") || text.contains("ocean") { return [[1, 0, 0]] }
        if text.contains("amber") || text.contains("sunset") { return [[0, 1, 0]] }
        return [[0, 0, 1]]
    }
    func release() { releaseCount += 1 }
}

@MainActor struct MeetingSemanticSearchTests {
    private func root() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("semantic-tests-\(UUID())") }
    private func meeting(_ number: Int, notes: String) -> Meeting {
        var m = TestFixtures.meeting(id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", number))!, title: "Review \(number)")
        m.summary = ""; m.personalNotes = notes
        m.recordedAt = Date(timeIntervalSince1970: 1_780_000_000 + Double(number) * 86_400)
        return m
    }

    @Test func paraphrasesStayWithinScopeBeforeRanking() async throws {
        let root = root(); defer { try? FileManager.default.removeItem(at: root) }
        let model = TestMeetingEmbedder()
        let semantic = MeetingSemanticSearch(file: root.appendingPathComponent("vectors.json"), embedder: model)
        let index = MeetingChatIndex(url: root.appendingPathComponent("fts.sqlite"), semantic: semantic)
        let selected = meeting(1, notes: "The cerulean proposal needs approval.")
        let others = (2...40).map { meeting($0, notes: "The ocean proposal needs approval.") }
        let result = try await index.search(.init(question: "ocean", history: [], scope: .meeting(selected.id), meetings: [selected] + others))
        #expect(result.sources.count == 1)
        #expect(result.sources.first?.meetingID == selected.id)
        #expect(result.sources.first?.section == "Personal notes")
        #expect(result.notice?.contains("meaning-based") == true)
        // Irrelevant meetings were never encoded, rather than discarded after top-K.
        #expect(await model.encodings.count == 2)
        #expect(await model.releaseCount == 1)
    }

    @Test func recordingDatesRestrictSemanticCandidates() async throws {
        let root = root(); defer { try? FileManager.default.removeItem(at: root) }
        let model = TestMeetingEmbedder()
        let index = MeetingChatIndex(url: root.appendingPathComponent("fts.sqlite"),
            semantic: MeetingSemanticSearch(file: root.appendingPathComponent("vectors.json"), embedder: model))
        var today = meeting(1, notes: "Cerulean is approved."); today.recordedAt = Date()
        var old = meeting(2, notes: "Cerulean is rejected."); old.recordedAt = .distantPast
        let result = try await index.search(.init(question: "ocean today", history: [], scope: .allMeetings, meetings: [today, old]))
        #expect(result.sources.map(\.meetingID) == [today.id])
        #expect(await model.encodings.count == 2)
    }

    @Test func editsDeletionRestoreAndRelaunchNeverReturnStaleVectors() async throws {
        let root = root(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("vectors.json")
        let model = TestMeetingEmbedder()
        var m = meeting(1, notes: "Cerulean was approved.")
        let index = MeetingChatIndex(url: root.appendingPathComponent("fts.sqlite"), semantic: MeetingSemanticSearch(file: file, embedder: model))
        func request(_ word: String, _ meetings: [Meeting]) -> ChatRequest {
            .init(question: word, history: [], scope: .allMeetings, meetings: meetings)
        }
        let first = try await index.search(request("ocean", [m]))
        #expect(first.sources.count == 1)
        let newModel = TestMeetingEmbedder()
        let reopened = MeetingChatIndex(url: root.appendingPathComponent("reopened.sqlite"),
            semantic: MeetingSemanticSearch(file: file, embedder: newModel))
        #expect(try await reopened.search(request("ocean", [m])).sources.count == 1)
        #expect(await newModel.encodings.count == 1) // Only the query; passage vectors came from disk.
        m.personalNotes = "Amber replaced that proposal."
        #expect(try await reopened.search(request("ocean", [m])).sources.isEmpty)
        let changed = try await reopened.search(request("sunset", [m]))
        #expect(changed.sources.count == 1)
        #expect(changed.sources.first?.revision != first.sources.first?.revision)
        #expect(try await reopened.search(request("sunset", [])).sources.isEmpty)
        #expect(try await reopened.search(request("sunset", [m])).sources.count == 1)
        #expect(try root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func failedSemanticSearchKeepsKeywordResultsAndExplainsFallback() async throws {
        let root = root(); defer { try? FileManager.default.removeItem(at: root) }
        let model = TestMeetingEmbedder(failing: true)
        let index = MeetingChatIndex(url: root.appendingPathComponent("fts.sqlite"),
            semantic: MeetingSemanticSearch(file: root.appendingPathComponent("vectors.json"), embedder: model))
        let m = meeting(1, notes: "Cerulean approval is pending.")
        let result = try await index.search(.init(question: "Cerulean", history: [], scope: .allMeetings, meetings: [m]))
        #expect(result.sources.count == 1)
        #expect(result.notice?.contains("keyword matches only") == true)
        #expect(await model.releaseCount == 1)
    }

    @Test func cancellationReleasesModelWithoutFallingBack() async throws {
        let root = root(); defer { try? FileManager.default.removeItem(at: root) }
        let model = TestMeetingEmbedder(suspend: true)
        let index = MeetingChatIndex(url: root.appendingPathComponent("fts.sqlite"),
            semantic: MeetingSemanticSearch(file: root.appendingPathComponent("vectors.json"), embedder: model))
        let m = meeting(1, notes: "Cerulean was approved.")
        let task = Task { try await index.search(.init(question: "ocean", history: [], scope: .allMeetings, meetings: [m])) }
        while await model.encodings.isEmpty { await Task.yield() }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(await model.releaseCount == 1)
    }

    @Test func corruptionRebuildsCacheAndFusionKeepsExactMatches() async throws {
        let root = root(); defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("vectors.json")
        try Data("broken JSON".utf8).write(to: file)
        let model = TestMeetingEmbedder()
        let index = MeetingChatIndex(url: root.appendingPathComponent("fts.sqlite"),
            semantic: MeetingSemanticSearch(file: file, embedder: model))
        let m = meeting(1, notes: "Cerulean was approved.")
        #expect(try await index.search(.init(question: "ocean", history: [], scope: .allMeetings, meetings: [m])).sources.count == 1)
        let sources = MeetingChatIndex.sources(for: [m, meeting(2, notes: "Amber was approved.")]).filter { $0.section == "Personal notes" }
        let fused = MeetingSemanticSearch.merge(keyword: [sources[1]], semantic: [.init(sourceID: sources[0].id, score: 0.8)], candidates: sources)
        #expect(Set(fused.map(\.id)) == Set(sources.map(\.id)))
    }

    @Test func meetingTitleDoesNotTurnUnrelatedPassagesIntoSemanticEvidence() async throws {
        let root = root(); defer { try? FileManager.default.removeItem(at: root) }
        let model = TestMeetingEmbedder()
        let index = MeetingChatIndex(url: root.appendingPathComponent("fts.sqlite"),
            semantic: MeetingSemanticSearch(file: root.appendingPathComponent("vectors.json"), embedder: model))
        var m = meeting(1, notes: "Amber was approved.")
        m.title = "Cerulean review"
        let result = try await index.search(.init(question: "ocean", history: [], scope: .allMeetings, meetings: [m]))
        #expect(result.sources.isEmpty)
        #expect(await model.encodings == ["ocean", "Personal notes: Amber was approved."])
    }

    @Test func oldTitleWeightedVectorsAreRebuilt() async throws {
        let root = root(); defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("vectors.json")
        let m = meeting(1, notes: "Cerulean was approved.")
        let source = try #require(MeetingChatIndex.sources(for: [m]).first { $0.section == "Personal notes" })
        let oldCache: [String: Any] = ["model": "test-semantic-v1", "entries": [
            source.id: ["revision": source.revision, "vectors": [[0.0, 1.0, 0.0]]]
        ]]
        try JSONSerialization.data(withJSONObject: oldCache).write(to: file)
        let model = TestMeetingEmbedder()
        let index = MeetingChatIndex(url: root.appendingPathComponent("fts.sqlite"),
            semantic: MeetingSemanticSearch(file: file, embedder: model))
        let result = try await index.search(.init(question: "ocean", history: [], scope: .allMeetings, meetings: [m]))
        #expect(result.sources.map(\.id) == [source.id])
        #expect(await model.encodings.count == 2)
    }
}

@MainActor struct MeetingRetrievalQualityTests {
    private func meeting(title: String = "Buddhafield") -> Meeting {
        var result = TestFixtures.meeting(id: UUID(), title: title)
        result.summary = ""; result.personalNotes = ""; result.transcript = []; result.actionItems = []
        return result
    }

    @Test func exactBodyEvidenceIsNotCrowdedOutByMatchingMeetingTitles() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let index = MeetingChatIndex(url: root.appendingPathComponent("fts.sqlite"))
        var m = meeting()
        m.transcript = (0..<30).map { _ in .init(speaker: "Speaker 1", timestamp: "00:01", text: "The community met every Sunday.") }
        m.transcript += ["He", "And", "It", "Um"].map { .init(speaker: "Speaker 1", timestamp: "00:02", text: $0) }
        let relevant = TranscriptSegment(speaker: "Speaker 1", timestamp: "04:07", text: "In 2006, former members publicly challenged the leader and the group split.")
        m.transcript.append(relevant)
        let canonical = try #require(MeetingChatIndex.sources(for: [m]).first { $0.passageID == relevant.id })
        let result = try await index.search(.init(question: "What happened in 2006 in the Buddhafield recording?", history: [], scope: .allMeetings, meetings: [m]))
        #expect(result.sources == [canonical])
        #expect(result.sources.first?.timestamp == "04:07")
    }

    @Test func fillerFragmentsStayStoredButDoNotBecomeSearchEvidence() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = TestMeetingEmbedder()
        let index = MeetingChatIndex(url: root.appendingPathComponent("fts.sqlite"),
            semantic: MeetingSemanticSearch(file: root.appendingPathComponent("vectors.json"), embedder: model))
        var m = meeting()
        let fillers = ["He", "And", "It was", "Um", "...", ""]
        m.transcript = (fillers + ["2006", "Alex", "No."]).map { .init(speaker: "Speaker 1", timestamp: "00:01", text: $0) }
        let allSources = MeetingChatIndex.sources(for: [m]).filter { $0.section == "Transcript" }
        #expect(allSources.count == m.transcript.count)
        let result = try await index.search(.init(question: "Buddhafield", history: [], scope: .allMeetings, meetings: [m]))
        let usefulIDs = Set(m.transcript.suffix(3).map(\.id))
        #expect(Set(result.sources.compactMap(\.passageID)) == usefulIDs)
        #expect(result.sources.allSatisfy { allSources.contains($0) })
        #expect(await model.encodings.count == 4) // Query and three useful short passages.
    }

    @Test func titleOnlyQuestionCanStillFindMeetingContent() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let index = MeetingChatIndex(url: root.appendingPathComponent("fts.sqlite"))
        var m = meeting(title: "Cobalt")
        m.personalNotes = "The design was approved."
        let result = try await index.search(.init(question: "Cobalt", history: [], scope: .allMeetings, meetings: [m]))
        #expect(result.sources.first?.text == m.personalNotes)
    }

    @Test func followUpRehydratesOnlyCitedSources() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let index = MeetingChatIndex(url: root.appendingPathComponent("fts.sqlite"))
        var m = meeting()
        m.summary = "The community met every Sunday."
        m.personalNotes = "The budget is approved."
        let sources = MeetingChatIndex.sources(for: [m]).filter { $0.section != "Action counts" }
        #expect(sources.count == 2)
        let request = ChatRequest(question: "Make that shorter", history: [
            .init(isUser: false, text: "The budget is approved. [s2]", sources: sources)
        ], scope: .allMeetings, meetings: [m])
        let result = try await index.search(request, reusingPreviousSources: true)
        #expect(result.sources.map(\.section) == ["Personal notes"])
        #expect(result.notice?.contains("changed") == false)
    }

    @Test func uncitedOldAnswersDoNotSupplyFollowUpEvidence() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let index = MeetingChatIndex(url: root.appendingPathComponent("fts.sqlite"))
        var m = meeting(); m.summary = "The budget is approved."
        let request = ChatRequest(question: "Make that shorter", history: [
            .init(isUser: false, text: "An old answer without a source.", sources: MeetingChatIndex.sources(for: [m]))
        ], scope: .allMeetings, meetings: [m])
        let result = try await index.search(request, reusingPreviousSources: true)
        #expect(result.sources.isEmpty)
        #expect(result.directAnswer != nil)
    }
}

@MainActor struct BundledMeetingEmbeddingTests {
    #if targetEnvironment(simulator)
    @Test func simulatorFallsBackBeforeTouchingMLX() async throws {
        let model = BundledMeetingEmbedder()
        await #expect(throws: (any Error).self) { try await model.encode("Camera battery usage") }
        await model.release()
    }
    #endif
    // Explicit opt-in because this executes actual MLX kernels rather than a test embedder.
    #if PEACH_AI_SMOKE && !targetEnvironment(simulator)
    @Test(.timeLimit(.minutes(5))) func realMiniLMFindsParaphraseAndReleases() async throws {
        let model = BundledMeetingEmbedder()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("real-embedding-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let search = MeetingSemanticSearch(file: root.appendingPathComponent("vectors.json"), embedder: model)
        var m = TestFixtures.meeting(id: UUID(), title: "Camera performance")
        m.summary = "Taking photographs rapidly drains the phone battery."
        let sources = MeetingChatIndex.sources(for: [m]).filter { $0.section == "Summary" }
        let hits = try await search.search(question: "Why does using the camera consume so much power?", candidates: sources, library: sources)
        #expect(hits.first?.sourceID == sources.first?.id)
        print("MiniLM paraphrase cosine: \(hits.first?.score ?? -1)")
        let query = try await model.encode("Why does using the camera consume so much power?")[0]
        let unrelated = try await model.encode("The team ordered coffee and selected new office chairs.")[0]
        // Regression: the generic loader used CLS pooling when a legacy config key was absent.
        #expect(vDSP.dot(query, unrelated) < 0.35)
        let chunks = try await model.encode(String(repeating: "An unusually long conversation with several detailed technical observations. ", count: 80))
        #expect(chunks.count > 1)
        #expect(chunks.allSatisfy { $0.count == 384 })
        await model.release()
        #expect(await !model.isLoaded)
    }
    #endif
}

private actor PreparationGateEmbedder: MeetingEmbedding {
    nonisolated let identity = "preparation-gate-v1"
    private(set) var encodings: [String] = []
    private(set) var releaseCount = 0
    private var continuation: CheckedContinuation<Void, Never>?
    private let pauseAt: Int
    var isWaiting: Bool { continuation != nil }

    init(pauseAt: Int) { self.pauseAt = pauseAt }
    func encode(_ text: String) async throws -> [[Float]] {
        encodings.append(text)
        if encodings.count == pauseAt {
            await withCheckedContinuation { continuation = $0 }
        }
        // Deliberately ignores cancellation: the cache must check before committing.
        return [[1, 0, 0]]
    }
    func resume() { continuation?.resume(); continuation = nil }
    func release() { releaseCount += 1 }
}

private actor EmbeddingCallbackLog {
    private(set) var encodingCounts: [Int] = []
    func append(_ count: Int) { encodingCounts.append(count) }
}

@MainActor struct MeetingSearchPreparationTests {
    private func meeting(_ number: Int, notes: String) -> Meeting {
        var result = TestFixtures.meeting(id: UUID(), title: "Review \(number)")
        result.summary = ""; result.personalNotes = notes
        result.transcript = []; result.actionItems = []
        return result
    }
    private func root() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("search-preparation-\(UUID())")
    }

    @Test func preparedSearchOnlyEncodesTheQuestionAndDoesNotRewriteCache() async throws {
        let root = root(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("vectors.json")
        let model = TestMeetingEmbedder()
        let index = MeetingChatIndex(url: root.appendingPathComponent("fts.sqlite"),
            semantic: MeetingSemanticSearch(file: file, embedder: model))
        let meetings = [meeting(1, notes: "Cerulean was approved."), meeting(2, notes: "Amber was approved.")]
        try await index.prepare(meetings)
        #expect(await model.encodings.count == 2)
        #expect(await model.releaseCount == 1)
        let marker = Date(timeIntervalSince1970: 100)
        try FileManager.default.setAttributes([.modificationDate: marker], ofItemAtPath: file.path)
        let originalData = try Data(contentsOf: file)

        try await index.prepare(meetings)
        #expect(await model.encodings.count == 2)
        #expect(await model.releaseCount == 1) // No model work or release for a clean preparation pass.
        let result = try await index.search(.init(question: "ocean", history: [], scope: .allMeetings, meetings: meetings))
        #expect(result.sources.map(\.meetingID) == [meetings[0].id])
        #expect(await model.encodings == ["Personal notes: Cerulean was approved.", "Personal notes: Amber was approved.", "ocean"])
        #expect(try Data(contentsOf: file) == originalData)
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date == marker)
    }

    @Test func preparationOnlyRebuildsEditedSourcesAndPrunesDeletedMeetingsAcrossRelaunch() async throws {
        let root = root(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("vectors.json")
        let model = TestMeetingEmbedder()
        let index = MeetingChatIndex(url: root.appendingPathComponent("fts.sqlite"),
            semantic: MeetingSemanticSearch(file: file, embedder: model))
        var first = meeting(1, notes: "Cerulean was approved.")
        let second = meeting(2, notes: "Amber was approved.")
        try await index.prepare([first, second])
        first.personalNotes = "Cerulean needs approval."
        try await index.prepare([first, second])
        #expect(await model.encodings.count == 3)
        try await index.prepare([first])
        #expect(await model.encodings.count == 3)
        let stored = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let entries = try #require(stored["entries"] as? [String: Any])
        #expect(entries.count == 1)
        #expect(entries.keys.allSatisfy { $0.hasPrefix(first.id.uuidString) })
        let reopenedModel = TestMeetingEmbedder()
        let reopened = MeetingChatIndex(url: root.appendingPathComponent("reopened.sqlite"),
            semantic: MeetingSemanticSearch(file: file, embedder: reopenedModel))
        try await reopened.prepare([first])
        #expect(await reopenedModel.encodings.isEmpty)
        // A restored meeting has to be embedded again; deleted vectors aren't resurrected.
        try await reopened.prepare([first, second])
        #expect(await reopenedModel.encodings == ["Personal notes: Amber was approved."])
    }

    @Test(.timeLimit(.minutes(1))) func cancelledPreparationSavesCompletedSourcesButNeverTheInterruptedSource() async throws {
        let root = root(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("vectors.json")
        let model = PreparationGateEmbedder(pauseAt: 2)
        let index = MeetingChatIndex(url: root.appendingPathComponent("fts.sqlite"),
            semantic: MeetingSemanticSearch(file: file, embedder: model))
        let meetings = [meeting(1, notes: "Cerulean was approved."), meeting(2, notes: "Amber was approved.")]
        let task = Task { try await index.prepare(meetings) }
        while !(await model.isWaiting) { await Task.yield() }
        task.cancel()
        await model.resume()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(await model.releaseCount == 1)

        let resumedModel = PreparationGateEmbedder(pauseAt: .max)
        let resumed = MeetingChatIndex(url: root.appendingPathComponent("resumed.sqlite"),
            semantic: MeetingSemanticSearch(file: file, embedder: resumedModel))
        try await resumed.prepare(meetings)
        #expect(await resumedModel.encodings == ["Personal notes: Amber was approved."])
    }

    @Test func embeddingCallbackIsSkippedForStructuredAnswersFollowUpsAndEmptyScopes() async throws {
        let root = root(); defer { try? FileManager.default.removeItem(at: root) }
        let model = TestMeetingEmbedder()
        let callback = EmbeddingCallbackLog()
        let index = MeetingChatIndex(url: root.appendingPathComponent("fts.sqlite"),
            semantic: MeetingSemanticSearch(file: root.appendingPathComponent("vectors.json"), embedder: model))
        var m = meeting(1, notes: "Cerulean was approved.")
        m.summary = "Cerulean proposal review."
        let before: @Sendable () async throws -> Void = {
            await callback.append(model.encodings.count)
        }
        _ = try await index.search(.init(question: "Summarize this", history: [], scope: .meeting(m.id), meetings: [m]),
                                   reusingPreviousSources: false, beforeEmbedding: before)
        _ = try await index.search(.init(question: "How many action items?", history: [], scope: .meeting(m.id), meetings: [m]),
                                   reusingPreviousSources: false, beforeEmbedding: before)
        _ = try await index.search(.init(question: "ocean", history: [], scope: .meeting(UUID()), meetings: [m]),
                                   reusingPreviousSources: false, beforeEmbedding: before)
        let sources = MeetingChatIndex.sources(for: [m]).filter { $0.section == "Summary" }
        _ = try await index.search(.init(question: "Make that shorter", history: [
            .init(isUser: false, text: "Cerulean proposal review. [s1]", sources: sources)
        ], scope: .meeting(m.id), meetings: [m]), reusingPreviousSources: true, beforeEmbedding: before)
        #expect(await callback.encodingCounts.isEmpty)
        #expect(await model.encodings.isEmpty)
        _ = try await index.search(.init(question: "ocean", history: [], scope: .meeting(m.id), meetings: [m]),
                                   reusingPreviousSources: false, beforeEmbedding: before)
        #expect(await callback.encodingCounts == [0])
        #expect(await model.encodings.count == 3)
    }

    @Test func cancellationAtEmbeddingBoundaryNeverLoadsMiniLMOrFallsBack() async throws {
        let root = root(); defer { try? FileManager.default.removeItem(at: root) }
        let model = TestMeetingEmbedder()
        let index = MeetingChatIndex(url: root.appendingPathComponent("fts.sqlite"),
            semantic: MeetingSemanticSearch(file: root.appendingPathComponent("vectors.json"), embedder: model))
        let m = meeting(1, notes: "Cerulean was approved.")
        await #expect(throws: CancellationError.self) {
            try await index.search(.init(question: "ocean", history: [], scope: .allMeetings, meetings: [m]),
                                   reusingPreviousSources: false, beforeEmbedding: { throw CancellationError() })
        }
        #expect(await model.encodings.isEmpty)
        #expect(await model.releaseCount == 0)
    }

    @Test func preparationKeepsCanonicalIDsAndSkipsFillerAndStructuredCountVectors() async throws {
        let root = root(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("vectors.json")
        let model = TestMeetingEmbedder()
        let index = MeetingChatIndex(url: root.appendingPathComponent("fts.sqlite"),
            semantic: MeetingSemanticSearch(file: file, embedder: model))
        var m = meeting(1, notes: "")
        m.transcript = ["He", "Um", "2006", "No."].map {
            .init(speaker: "Speaker 1", timestamp: "00:01", text: $0)
        }
        try await index.prepare([m])
        #expect(await model.encodings == ["Transcript: Speaker 1: 2006", "Transcript: Speaker 1: No."])
        let usefulPassages = Set(m.transcript.suffix(2).map(\.id))
        let expected = Set(MeetingChatIndex.sources(for: [m]).filter {
            $0.passageID.map(usefulPassages.contains) == true
        }.map(\.id))
        let stored = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let entries = try #require(stored["entries"] as? [String: Any])
        #expect(Set(entries.keys) == expected)
    }
}
