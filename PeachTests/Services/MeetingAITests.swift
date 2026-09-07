import Foundation
import Testing
import SwiftData
import CryptoKit
@testable import Peach

@MainActor struct MeetingAITests {
    @Test func alignmentKeepsUnknownForOverlappingVoices() {
        var word = TranscriptSegment(speaker: "Unknown speaker", timestamp: "00:10", text: "Hello")
        word.startSeconds = 10; word.endSeconds = 11
        let one = TranscriptAlignment.align([word], speakers: [.init(speaker: "Alex", start: 9, end: 12)])
        #expect(one[0].speaker == "Alex")
        #expect(one[0].id == word.id)
        let overlap = TranscriptAlignment.align([word], speakers: [.init(speaker: "Alex", start: 9, end: 12), .init(speaker: "Sam", start: 10, end: 11)])
        #expect(overlap[0].speaker == "Unknown speaker")
    }
    @Test func generatedOutputMustReferenceExistingPassages() throws {
        let id = UUID()
        let text = """
        {"summary":"A draft is due.","decisions":[],"actions":[{"title":"Send draft","owner":null,"deadline":null,"sourceIDs":["\(id)"]}]}
        """
        let result = try LocalMeetingGenerator.decode(text, validIDs: [id])
        #expect(result.actions[0].owner.isEmpty)
        #expect(result.actions[0].deadline == nil)
        #expect(throws: (any Error).self) { try LocalMeetingGenerator.decode(text, validIDs: []) }
        #expect(throws: (any Error).self) { try LocalMeetingGenerator.decode("not json", validIDs: [id]) }
    }
    @Test func oldMeetingJSONDecodesWithoutAIFields() throws {
        let meeting = TestFixtures.meeting()
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(meeting)) as? [String: Any])
        json.removeValue(forKey: "ai")
        let restored = try JSONDecoder().decode(Meeting.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(restored.ai == nil)
        #expect(restored.title == meeting.title)
    }
    @Test func staleAICommitCannotOverwriteAnEdit() {
        let repo = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot())
        let original = repo.snapshot.meetings[0]
        var generated = original; generated.summary = "AI text"
        #expect(repo.updateSection(id: original.id, edit: .summary("My text")))
        #expect(!repo.commitAI(generated, expected: original))
        #expect(repo.snapshot.meetings[0].summary == "My text")
        #expect(repo.snapshot.meetings[0].ai?.editedSections.contains("summary") == true)
    }
    @Test func modelValidationRejectsTruncatedAndCorruptFiles() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let data = Data("valid model".utf8)
        let file = AIModelManifest.ModelFile(path: "model", bytes: Int64(data.count), sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
        try data.write(to: url)
        #expect(try ModelDisk.valid(url, file: file))
        try Data("bad".utf8).write(to: url)
        #expect(try !ModelDisk.valid(url, file: file))
        try Data(repeating: 0, count: data.count).write(to: url)
        #expect(try !ModelDisk.valid(url, file: file))
    }
    @Test func migrationPreservesV1MeetingAndDraft() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("Library.store")
        let meeting = TestFixtures.meeting()
        let draft = RecordingDraft(id: UUID(), startedAt: Date(), title: "Draft", notes: "Keep", attachments: [], audioFileNames: [], duration: 12)
        do {
            let schema = Schema(versionedSchema: PeachSchemaV1.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration("Peach", schema: schema, url: url, cloudKitDatabase: .none)])
            let context = ModelContext(container)
            context.insert(try PeachSchemaV1.SavedMeeting(meeting: meeting, position: 0))
            context.insert(PeachSchemaV1.Draft(id: draft.id, payload: try JSONEncoder().encode(draft)))
            try context.save()
        }
        let migrated = try LocalLibraryStore(url: url)
        #expect(try migrated.load().meetings == [meeting])
        #expect(try migrated.loadDraft() == draft)
        var updated = try migrated.load()
        updated.meetings[0].ai = MeetingAI()
        updated.meetings[0].ai?.state = .paused
        updated.meetings[0].ai?.decisions = [.init(text: "Keep history")]
        try migrated.save(updated)
        let reopened = try LocalLibraryStore(url: url)
        #expect(try reopened.load() == updated)
    }
}
