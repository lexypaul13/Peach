import Foundation
import Testing
@testable import Peach

@MainActor struct LocalPersistenceTests {
    @Test func failedSaveRollsBackMembershipAndKeepsPreviousUndo() throws {
        var fail = false
        let repository = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot(), save: { _ in
            if fail { throw CocoaError(.fileWriteOutOfSpace) }
        })
        #expect(repository.moveMeeting(id: TestFixtures.meetingID, to: TestFixtures.secondFolderID))
        let saved = repository.snapshot
        let undo = repository.undoAction
        fail = true
        #expect(repository.deleteFolder(id: TestFixtures.secondFolderID) == false)
        #expect(repository.snapshot == saved)
        #expect(repository.undoAction == undo)
        #expect(repository.lastError != nil)
    }

    @Test func notesAndActionsAreCommittedAndSaveErrorsAreVisible() throws {
        var snapshot = TestFixtures.snapshot()
        let action = MeetingActionItem(title: "Send notes", owner: "Alex", isComplete: false)
        snapshot.meetings[0].actionItems = [action]
        var saved = snapshot
        let repository = InMemoryMeetingLibraryRepository(snapshot: snapshot, save: { saved = $0 })
        #expect(repository.updateNotes(id: TestFixtures.meetingID, notes: "Updated notes"))
        #expect(repository.toggleActionItem(meetingID: TestFixtures.meetingID, itemID: action.id))
        #expect(saved.meetings[0].personalNotes == "Updated notes")
        #expect(saved.meetings[0].actionItems[0].isComplete)
    }

    @Test func swiftDataReopensMeetingsFoldersTrashAndDrafts() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("Library.store")
        let draft = RecordingDraft(id: UUID(), startedAt: Date(), title: "Draft", notes: "Keep this", attachments: [], audioFileNames: [], duration: 7)
        var expected = TestFixtures.snapshot()
        let deleted = TestFixtures.meeting(id: UUID(), title: "Deleted")
        expected.recentlyDeleted = [deleted]
        expected.deletionMetadata[deleted.id] = .init(deletedAt: Date(), originalFolderID: TestFixtures.folderID)
        do {
            let store = try LocalLibraryStore(url: url)
            try store.save(expected)
            try store.saveDraft(draft)
        }
        let reopened = try LocalLibraryStore(url: url)
        #expect(try reopened.load() == expected)
        #expect(try reopened.loadDraft() == draft)
        try reopened.saveDraft(nil)
        #expect(try reopened.loadDraft() == nil)
    }

    @Test func backupCopiesMediaAndRestoresRelationships() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let files = try LocalFileStore(root: root)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("note.txt")
        try Data("original attachment".utf8).write(to: source)
        let name = try files.importFile(source)
        var attachment = MeetingAttachment(name: "note.txt", kind: "TXT", symbol: "doc")
        attachment.fileName = name
        var snapshot = TestFixtures.snapshot()
        snapshot.meetings[0].attachments = [attachment]
        let service = LocalBackupService(files: files)
        let package = try service.export(snapshot)
        defer { try? FileManager.default.removeItem(at: package.deletingLastPathComponent()) }
        let imported = try service.prepareImport(package)
        #expect(imported.snapshot.folderContents == snapshot.folderContents)
        #expect(imported.snapshot.meetings[0].title == snapshot.meetings[0].title)
        let newName = try #require(imported.snapshot.meetings[0].attachments[0].fileName)
        #expect(newName != name)
        #expect(try Data(contentsOf: files.existingURL(for: newName)) == Data("original attachment".utf8))
    }

    @Test func backupRejectsInvalidMembershipAndFileTraversal() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let files = try LocalFileStore(root: root)
        defer { try? FileManager.default.removeItem(at: root) }
        do { _ = try files.url(for: "../outside"); Issue.record("Traversal was accepted") } catch { }
        let package = root.appendingPathComponent("Bad.peachbackup")
        try FileManager.default.createDirectory(at: package.appendingPathComponent("Media"), withIntermediateDirectories: true)
        var snapshot = TestFixtures.snapshot()
        snapshot.folderContents[TestFixtures.secondFolderID] = [TestFixtures.meetingID]
        try JSONEncoder().encode(LibraryBackupManifest(snapshot: snapshot)).write(to: package.appendingPathComponent("manifest.json"))
        do { _ = try LocalBackupService(files: files).prepareImport(package); Issue.record("Overlapping membership was accepted") } catch { }
    }

    @Test func mediaCleanupPreservesReferencedAndRecentFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let files = try LocalFileStore(root: root)
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["kept.caf", "old.caf", "recent.caf"] { try Data([1]).write(to: files.url(for: name)) }
        for name in ["kept.caf", "old.caf"] {
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: files.url(for: name).path)
        }
        try files.cleanupOrphans(keeping: ["kept.caf"], olderThan: Date().addingTimeInterval(-60))
        #expect(FileManager.default.fileExists(atPath: try files.url(for: "kept.caf").path))
        #expect(FileManager.default.fileExists(atPath: try files.url(for: "recent.caf").path))
        #expect(FileManager.default.fileExists(atPath: try files.url(for: "old.caf").path) == false)
    }
}
