import Foundation
import Testing
import PDFKit
@testable import Peach

struct ConversationExportTests {
    private func fixture() throws -> (MeetingConversation, Meeting) {
        var meeting = TestFixtures.meeting(id: UUID(), title: "Launch review")
        meeting.summary = "The launch is planned for October."
        meeting.personalNotes = "Alex owns the launch checklist."
        let sources = MeetingChatIndex.sources(for: [meeting])
        let summary = try #require(sources.first { $0.section == "Summary" })
        let notes = try #require(sources.first { $0.section == "Personal notes" })
        let chat = MeetingConversation(scope: .meeting(meeting.id), messages: [
            .init(isUser: true, text: "What did we decide?"),
            .init(isUser: false, text: "Launch in October [s2].", sources: [notes, summary]),
            .init(isUser: true, text: "Who owns it?"),
            .init(isUser: false, text: "Alex [s1]. October remains the target [s2].", sources: [notes, summary])
        ])
        return (chat, meeting)
    }

    @Test func citationsAreDocumentWideAndUnusedPassagesAreExcluded() throws {
        let (chat, meeting) = try fixture()
        let snapshot = ConversationExportSnapshot(conversation: chat, meetings: [meeting])
        #expect(snapshot.sources.count == 2)
        #expect(snapshot.messages[1].text == "Launch in October [1].")
        #expect(snapshot.messages[3].text == "Alex [2]. October remains the target [1].")
        #expect(snapshot.sources.allSatisfy { $0.state == nil })
        #expect(snapshot.sources[0].text == meeting.summary)
        var firstOnly = chat; firstOnly.messages = Array(chat.messages.prefix(2))
        #expect(ConversationExportSnapshot(conversation: firstOnly, meetings: [meeting]).sources.count == 1)
    }

    @Test func historicalSourcesRetainTextAndExposeChangesOrDeletion() throws {
        let (chat, original) = try fixture()
        var updated = original; updated.summary = "The launch moved to November."
        let changed = ConversationExportSnapshot(conversation: chat, meetings: [updated])
        #expect(changed.sources[0].text == original.summary)
        #expect(changed.sources[0].state?.contains("changed") == true)
        let deleted = ConversationExportSnapshot(conversation: chat, meetings: [])
        #expect(deleted.sources.allSatisfy { $0.state?.contains("unavailable") == true })
    }

    @Test func incompleteDraftsAndInternalErrorsNeverLeakIntoExports() throws {
        var (chat, meeting) = try fixture()
        for status in [ChatResponseStatus.failed, .interrupted, .pending] {
            chat.messages.append(.init(isUser: false, text: "UNVERIFIED DRAFT SECRET", status: status, notice: "INTERNAL ERROR"))
        }
        chat.messages.append(.init(isUser: false, text: "No evidence provided.", status: .failed, notice: ChatResponsePolicy.sourceValidationFailure))
        let snapshot = ConversationExportSnapshot(conversation: chat, meetings: [meeting])
        let text = LocalConversationExporter.markdown(snapshot)
        #expect(!text.contains("UNVERIFIED"))
        #expect(!text.contains("INTERNAL"))
        #expect(text.contains("No completed answer"))
        #expect(text.contains(ChatResponsePolicy.noEvidenceAnswer))
    }

    @Test func bothFormatsPreserveLongTextAndProduceUniqueFiles() async throws {
        var (chat, meeting) = try fixture()
        chat.messages.append(.init(isUser: false, text: String(repeating: "Résumé 日本 — a detailed discussion of the launch.\n", count: 400) + "END OF CONVERSATION"))
        let snapshot = ConversationExportSnapshot(conversation: chat, meetings: [meeting])
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let exporter = LocalConversationExporter(directory: directory)
        let markdown = try await exporter.export(snapshot, format: .markdown)
        let pdf = try await exporter.export(snapshot, format: .pdf)
        let second = try await exporter.export(snapshot, format: .markdown)
        Attachment.record(try Data(contentsOf: pdf), named: "Long conversation.pdf")
        Attachment.record(try Data(contentsOf: markdown), named: "Long conversation.md")
        #expect(markdown != second)
        #expect(try String(contentsOf: markdown, encoding: .utf8).contains("Résumé 日本"))
        let document = try #require(PDFDocument(url: pdf))
        #expect(document.pageCount > 1)
        #expect(document.string?.contains("END OF CONVERSATION") == true)
        #expect(document.string?.contains("Résumé 日本") == true)
        #expect(document.string?.contains("Excerpts as saved") == true)
        let stale = directory.appendingPathComponent("old.md")
        try Data("old".utf8).write(to: stale)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: stale.path)
        try exporter.cleanup(olderThan: Date().addingTimeInterval(-86_400))
        #expect(!FileManager.default.fileExists(atPath: stale.path))
        #expect(FileManager.default.fileExists(atPath: markdown.path))
    }

    @Test func failedExportCanBeRetriedWithoutReturningAPartialFile() async throws {
        let (chat, meeting) = try fixture()
        let snapshot = ConversationExportSnapshot(conversation: chat, meetings: [meeting])
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("blocking file".utf8).write(to: root)
        let exporter = LocalConversationExporter(directory: root)
        await #expect(throws: (any Error).self) { try await exporter.export(snapshot, format: .pdf) }
        try FileManager.default.removeItem(at: root)
        let url = try await exporter.export(snapshot, format: .pdf)
        #expect(PDFDocument(url: url) != nil)
    }

    @Test func snapshotStaysImmutableAndKeepsDifferentSourceRevisionsDistinct() throws {
        var (chat, meeting) = try fixture()
        let original = ConversationExportSnapshot(conversation: chat, meetings: [meeting])
        meeting.summary = "The launch moved to November."
        let source = try #require(MeetingChatIndex.sources(for: [meeting]).first { $0.section == "Summary" })
        chat.messages.append(.init(isUser: false, text: "Now November [s1].", sources: [source]))
        let updated = ConversationExportSnapshot(conversation: chat, meetings: [meeting])
        #expect(original.messages.count == 4)
        #expect(original.sources.allSatisfy { $0.state == nil })
        #expect(updated.sources.count == 3)
        #expect(updated.messages.last?.text == "Now November [3].")
        #expect(updated.sources[0].state != nil)
        #expect(updated.sources[2].state == nil)
    }

    @Test func transcriptExportsIncludeTimestampsAndCancelledExportsReturnNoFile() async throws {
        var (chat, meeting) = try fixture()
        let source = ChatSource(id: "historical-passage", meetingID: meeting.id, meetingTitle: meeting.title,
            section: "Transcript", timestamp: "12:34", text: "Alex: Please prepare the checklist.", revision: "old")
        chat.messages.append(.init(isUser: false, text: "Prepare a checklist [s1].", sources: [source]))
        let snapshot = ConversationExportSnapshot(conversation: chat, meetings: [meeting])
        #expect(LocalConversationExporter.markdown(snapshot).contains("Launch review · Transcript · 12:34"))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let exporter = LocalConversationExporter(directory: directory)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await exporter.export(snapshot, format: .pdf)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}
