import Foundation
import SwiftData
import Testing
@testable import Peach

nonisolated private struct TestChatService: MeetingChatService {
    var delay = false
    var fail = false
    func release() async {}
    func respond(_ request: ChatRequest, emit: @escaping @Sendable (ChatEvent) async throws -> Void) async throws {
        try await emit(.stage("Writing answer"))
        try await emit(.text("A partial answer"))
        if delay { try await Task.sleep(for: .seconds(10)) }
        if fail { throw AIError.message("Test failure") }
        try await emit(.complete("A complete answer", [], nil))
    }
}
struct MeetingChatSearchTests {
    private func index() -> (URL, MeetingChatIndex) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        return (root, MeetingChatIndex(url: root.appendingPathComponent("search.sqlite")))
    }
    @Test func scopesNotesUpdatesAndMissingEvidence() async throws {
        let (root, search) = index(); defer { try? FileManager.default.removeItem(at: root) }
        var meetings = TestFixtures.snapshot().meetings
        meetings[0].personalNotes = "The cobalt budget is confidential and still undecided."
        let selected = meetings[0].id
        let result = try await search.search(.init(question: "What about cobalt?", history: [], scope: .meeting(selected), meetings: meetings))
        #expect(result.sources.contains { $0.section == "Personal notes" })
        #expect(result.sources.allSatisfy { $0.meetingID == selected })
        meetings[0].personalNotes = "The amber budget is approved."
        let removed = try await search.search(.init(question: "cobalt", history: [], scope: .allMeetings, meetings: meetings))
        #expect(removed.sources.isEmpty)
        let noMeetings = try await search.search(.init(question: "amber", history: [], scope: .allMeetings, meetings: []))
        #expect(noMeetings.sources.isEmpty)
    }
    @Test func citationsRejectMissingUnknownAndUncitedParagraphs() throws {
        let source = MeetingChatIndex.sources(for: TestFixtures.snapshot().meetings)[0]
        #expect(throws: (any Error).self) { try ChatCitationValidator.validate("An unsupported claim", sources: [source]) }
        #expect(throws: (any Error).self) { try ChatCitationValidator.validate("Claim [s2]", sources: [source]) }
        #expect(throws: (any Error).self) { try ChatCitationValidator.validate("Claim [s1]\n\nAnother claim", sources: [source]) }
        #expect(try ChatCitationValidator.validate("Claim [s1]", sources: [source]) == [source])
    }
    @Test func actionCountsUseSavedCompletionAndDates() async throws {
        let (root, search) = index(); defer { try? FileManager.default.removeItem(at: root) }
        var meeting = TestFixtures.snapshot().meetings[0]
        meeting.recordedAt = Date()
        meeting.actionItems = [.init(title: "Send notes", owner: "Alex", isComplete: true), .init(title: "Check design", owner: "", isComplete: false)]
        let result = try await search.search(.init(question: "How many action items today?", history: [], scope: .allMeetings, meetings: [meeting]))
        #expect(result.directAnswer?.contains("1 open") == true)
        #expect(result.directAnswer?.contains("1 completed") == true)
        meeting.recordedAt = Date.distantPast
        let past = try await search.search(.init(question: "How many action items today?", history: [], scope: .allMeetings, meetings: [meeting]))
        #expect(past.sources.isEmpty)
    }
    @Test func emptyActionScopeAnswersInProseWithoutDumpingIndexText() async throws {
        let (root, search) = index(); defer { try? FileManager.default.removeItem(at: root) }
        let meetings = (0..<3).map { TestFixtures.meeting(id: UUID(), title: $0 == 1 ? "Alex" : "") }
        #expect(meetings.allSatisfy { $0.actionItems.isEmpty })
        let result = try await search.search(.init(question: "What action items are still open?", history: [], scope: .allMeetings, meetings: meetings))
        let answer = try #require(result.directAnswer)
        #expect(answer.contains("No action items are saved yet in these 3 meetings"))
        // The regression: raw "Action counts" index text must never reach the user.
        #expect(!answer.contains("Saved action items:"))
        #expect(!answer.contains("0 open"))
        #expect(!answer.contains("total action items"))
        #expect(answer.components(separatedBy: "\n\n").count == 1)
        #expect(result.sources.count == 3)
    }
    @Test func noOpenItemsReportsCompletedOnesInsteadOfZeroRows() async throws {
        let (root, search) = index(); defer { try? FileManager.default.removeItem(at: root) }
        var meeting = TestFixtures.snapshot().meetings[0]
        meeting.actionItems = [.init(title: "Send notes", owner: "Alex", isComplete: true), .init(title: "File ticket", owner: "", isComplete: true)]
        let result = try await search.search(.init(question: "What action items are still open?", history: [], scope: .allMeetings, meetings: [meeting]))
        let answer = try #require(result.directAnswer)
        #expect(answer.contains("No open action items."))
        #expect(answer.contains("All 2 saved action items"))
        #expect(answer.contains("marked complete"))
        #expect(result.sources.count == 1)
    }
    @Test func openItemsStillCiteTheItemsThemselves() async throws {
        let (root, search) = index(); defer { try? FileManager.default.removeItem(at: root) }
        var meeting = TestFixtures.snapshot().meetings[0]
        meeting.actionItems = [.init(title: "Send notes", owner: "Alex", isComplete: false)]
        let result = try await search.search(.init(question: "What action items are still open?", history: [], scope: .allMeetings, meetings: [meeting]))
        #expect(result.directAnswer == nil)
        #expect(result.sources.allSatisfy { $0.section == "Action items" })
    }
    @Test func countAnswerBreaksDownOnlyMeetingsHoldingItems() async throws {
        let (root, search) = index(); defer { try? FileManager.default.removeItem(at: root) }
        var withItems = TestFixtures.meeting(id: UUID(), title: "Alex")
        withItems.actionItems = [.init(title: "Send notes", owner: "Alex", isComplete: false), .init(title: "File ticket", owner: "", isComplete: true)]
        let empty = TestFixtures.meeting(id: UUID(), title: "Planning")
        let result = try await search.search(.init(question: "How many action items do I have?", history: [], scope: .allMeetings, meetings: [withItems, empty]))
        let answer = try #require(result.directAnswer)
        #expect(answer.hasPrefix("These 2 meetings have 2 saved action items: 1 open, 1 completed."))
        #expect(answer.contains("Alex \u{2014} 1 open, 1 completed. [s1]"))
        #expect(!answer.contains("Planning \u{2014}"))
    }
    @Test func greetingsAnswerWithoutRetrievalOrModel() async throws {
        let (root, search) = index(); defer { try? FileManager.default.removeItem(at: root) }
        let result = try await search.search(.init(question: "Hi", history: [], scope: .allMeetings, meetings: TestFixtures.snapshot().meetings))
        #expect(result.directAnswer?.contains("I answer questions about your saved meetings") == true)
        #expect(result.sources.isEmpty)
        #expect(MeetingChatIndex.smallTalkReply(for: "hello there!") != nil)
        #expect(MeetingChatIndex.smallTalkReply(for: "hi, what did we decide about pricing?") == nil)
    }
    @Test func unprocessedRecordingsSaySoInsteadOfBlamingTheQuestion() async throws {
        let (root, search) = index(); defer { try? FileManager.default.removeItem(at: root) }
        // A saved recording that AI never processed: no summary, no notes, no transcript, no decisions.
        func unprocessed(_ title: String) -> Meeting {
            var meeting = TestFixtures.meeting(id: UUID(), title: title)
            meeting.summary = ""; meeting.personalNotes = ""; meeting.transcript = []; meeting.actionItems = []
            return meeting
        }
        let result = try await search.search(.init(question: "What were the main decisions?", history: [], scope: .allMeetings, meetings: [unprocessed("")]))
        let answer = try #require(result.directAnswer)
        #expect(answer.contains("\u{201C}Untitled meeting\u{201D} has no transcript or summary yet"))
        #expect(answer.contains("Process recording"))
        #expect(!answer.contains("different date range"))
        let many = try await search.search(.init(question: "What were the main decisions?", history: [], scope: .allMeetings, meetings: [unprocessed(""), unprocessed("Alex")]))
        #expect(many.directAnswer?.hasPrefix("These 2 meetings have no transcripts or summaries yet") == true)
        // One processed meeting in scope means the question, not the library, came up short.
        let mixed = try await search.search(.init(question: "What about tungsten?", history: [], scope: .allMeetings, meetings: [unprocessed(""), TestFixtures.meeting(id: UUID(), title: "Alex")]))
        #expect(mixed.directAnswer?.contains("couldn\u{2019}t find relevant saved content") == true)
    }
    @Test func decisionQuestionsUseTheDecisionsSection() async throws {
        let (root, search) = index(); defer { try? FileManager.default.removeItem(at: root) }
        var meeting = TestFixtures.snapshot().meetings[0]
        meeting.ai = MeetingAI(decisions: [.init(text: "We ship the beige palette in October.")])
        let result = try await search.search(.init(question: "What were the main decisions?", history: [], scope: .allMeetings, meetings: [meeting]))
        #expect(result.directAnswer == nil)
        #expect(result.sources.contains { $0.section == "Decisions" && $0.text.contains("beige palette") })
    }
    @Test func decisionQuestionsFallBackToSummaryWhenNoneWereGenerated() async throws {
        let (root, search) = index(); defer { try? FileManager.default.removeItem(at: root) }
        var meeting = TestFixtures.snapshot().meetings[0]
        meeting.summary = "The team chose the local-first capture path."
        let result = try await search.search(.init(question: "What did we decide?", history: [], scope: .allMeetings, meetings: [meeting]))
        #expect(result.directAnswer == nil)
        #expect(result.sources.contains { $0.section == "Summary" })
    }
    @Test func explicitDateRangesAndInvalidDates() async throws {
        let (root, search) = index(); defer { try? FileManager.default.removeItem(at: root) }
        let range = try #require(MeetingChatIndex.dateInterval(question: "2026-09-01 through 2026-09-06", now: Date()))
        #expect(Calendar.current.dateComponents([.day], from: range.start, to: range.end).day == 6)
        let invalid = try await search.search(.init(question: "Summarize 2026-99-99", history: [], scope: .allMeetings, meetings: TestFixtures.snapshot().meetings))
        #expect(invalid.sources.isEmpty)
        #expect(invalid.directAnswer?.contains("valid date") == true)
    }
    @Test func followUpIncludesRecentQuestionContext() async throws {
        let (root, search) = index(); defer { try? FileManager.default.removeItem(at: root) }
        var meeting = TestFixtures.snapshot().meetings[0]
        meeting.personalNotes = "Cobalt launch remains undecided."
        let result = try await search.search(.init(question: "Was it decided?", history: [.init(isUser: true, text: "Tell me about cobalt")], scope: .allMeetings, meetings: [meeting]))
        #expect(result.sources.contains { $0.text.contains("Cobalt") })
    }
    @Test func largeLibraryReportsLimitedCoverage() async throws {
        let (root, search) = index(); defer { try? FileManager.default.removeItem(at: root) }
        let meetings = (0..<20).map { TestFixtures.meeting(id: UUID(), title: "Planning \($0)") }
        let result = try await search.search(.init(question: "Summarize my meetings", history: [], scope: .allMeetings, meetings: meetings))
        #expect(result.sources.count <= 12)
        #expect(result.notice?.contains("not an exhaustive") == true)
    }
}

@MainActor struct MeetingChatLifecycleTests {
    private func wait(_ condition: () -> Bool) async throws {
        for _ in 0..<200 { if condition() { return }; try await Task.sleep(for: .milliseconds(10)) }
        Issue.record("Chat did not reach expected state")
    }
    @Test func savesBeforeInferenceStopsAndRetriesWithoutDuplicateQuestions() async throws {
        let repo = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot())
        let chat = MeetingChatViewModel(repository: repo, service: TestChatService(delay: true))
        chat.draft = "What happened?"; chat.send(); chat.send()
        #expect(repo.snapshot.conversations?.first?.messages.count == 2)
        try await wait { chat.visibleText == "A partial answer" }
        chat.stop()
        try await wait { !chat.isBusy }
        #expect(chat.conversation?.messages.last?.status == .interrupted)
        #expect(chat.conversation?.messages.last?.text == "A partial answer")
        chat.retry()
        #expect(chat.conversation?.messages.filter(\.isUser).count == 1)
        chat.stop(); try await wait { !chat.isBusy }
    }
    @Test func rejectsStaleContentAndPreservesHistory() async throws {
        let repo = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot())
        let chat = MeetingChatViewModel(repository: repo, service: TestChatService(delay: true))
        chat.draft = "What happened?"; chat.send()
        try await wait { chat.visibleText == "A partial answer" }
        #expect(repo.updateNotes(id: repo.snapshot.meetings[0].id, notes: "Changed"))
        chat.refresh()
        try await wait { !chat.isBusy }
        #expect(chat.conversation?.messages.last?.status == .interrupted)
        let original = try #require(chat.selectedID)
        chat.newChat(scope: .meeting(repo.snapshot.meetings[0].id))
        #expect(chat.selectedID == nil)
        #expect(chat.history.contains { $0.id == original })
    }
    @Test func failedPersistenceDoesNotStartAnswerAndRelaunchRecoversPending() {
        let repo = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot(), save: { _ in throw CocoaError(.fileWriteOutOfSpace) })
        let chat = MeetingChatViewModel(repository: repo, service: TestChatService())
        chat.draft = "Question"; chat.send()
        #expect(!chat.isBusy)
        #expect(chat.error != nil)
        #expect(repo.snapshot.conversations == nil)
        var snapshot = TestFixtures.snapshot()
        snapshot.conversations = [.init(scope: .allMeetings, messages: [.init(isUser: true, text: "Question"), .init(isUser: false, text: "Partial", status: .pending)])]
        let recovered = MeetingChatViewModel(repository: InMemoryMeetingLibraryRepository(snapshot: snapshot), service: TestChatService())
        #expect(recovered.history.first?.messages.last?.status == .interrupted)
    }
    @Test func chatCheckpointsAvoidMeetingWritesAndRollbackOnFailure() {
        var meetingWrites = 0
        var fail = false
        let repo = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot(), save: { _ in meetingWrites += 1 }, saveConversations: { _ in
            if fail { throw CocoaError(.fileWriteOutOfSpace) }
        })
        let chats = [MeetingConversation(scope: .allMeetings)]
        #expect(repo.saveConversations(chats))
        #expect(meetingWrites == 0)
        fail = true
        #expect(!repo.saveConversations([]))
        #expect(repo.snapshot.conversations == chats)
    }
    @Test func conversationsMigratePersistAndTravelInBackups() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let files = try LocalFileStore(root: root)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("Library.store")
        let meeting = TestFixtures.snapshot().meetings[0]
        do {
            let schema = Schema(versionedSchema: PeachSchemaV2.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration("Peach", schema: schema, url: url, cloudKitDatabase: .none)])
            let context = ModelContext(container)
            context.insert(try PeachSchemaV2.SavedMeeting(meeting: meeting, position: 0))
            try context.save()
        }
        let store = try LocalLibraryStore(url: url)
        var snapshot = try store.load()
        #expect(snapshot.meetings.first?.title == meeting.title)
        #expect(snapshot.conversations == nil)
        snapshot.conversations = [.init(scope: .meeting(meeting.id), messages: [.init(isUser: true, text: "Question")])]
        try store.save(snapshot)
        snapshot.conversations?[0].messages.append(.init(isUser: false, text: "Saved response"))
        try store.saveConversations(snapshot.conversations ?? [])
        #expect(try LocalLibraryStore(url: url).load().conversations == snapshot.conversations)
        let backup = LocalBackupService(files: files)
        let package = try backup.export(snapshot)
        defer { try? FileManager.default.removeItem(at: package.deletingLastPathComponent()) }
        #expect(try backup.prepareImport(package).snapshot.conversations == snapshot.conversations)
        var manifest = LibraryBackupManifest(snapshot: snapshot)
        manifest.version = 2; manifest.snapshot.conversations = nil
        try JSONEncoder().encode(manifest).write(to: package.appendingPathComponent("manifest.json"))
        #expect(try backup.prepareImport(package).snapshot.conversations == nil)
    }
}

struct MeetingChatScaleTests {
    @Test func indexesFiveHundredHourLongTranscripts() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let meetings = (0..<500).map { index in
            var meeting = TestFixtures.meeting(id: UUID(), title: "Meeting \(index)")
            meeting.durationSeconds = 3600
            meeting.transcript = (0..<120).map { passage in
                TranscriptSegment(speaker: "Speaker 1", timestamp: "\(passage / 2):00", text: "Project cobalt \(index). " + String(repeating: "We discussed the roadmap, reviewed the evidence, and agreed to revisit the delivery schedule. ", count: 5))
            }
            return meeting
        }
        let index = MeetingChatIndex(url: root.appendingPathComponent("search.sqlite"))
        let started = Date()
        try await index.update(meetings)
        let buildSeconds = Date().timeIntervalSince(started)
        let queryStart = Date()
        let result = try await index.search(.init(question: "What happened to cobalt?", history: [], scope: .meeting(meetings[499].id), meetings: meetings))
        #expect(!result.sources.isEmpty)
        #expect(result.sources.allSatisfy { $0.meetingID == meetings[499].id })
        Attachment.record("500 meetings, 60,000 passages; index seconds: \(buildSeconds); scoped query seconds: \(Date().timeIntervalSince(queryStart))", named: "Search performance")
    }
}
