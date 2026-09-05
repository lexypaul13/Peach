import Foundation
import Testing
@testable import Peach

@MainActor
struct MeetingLibraryRepositoryTests {
    @Test
    func movingMeetingMaintainsExactlyOneFolderMembership() {
        let repository = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot())

        let moved = repository.moveMeeting(id: TestFixtures.meetingID, to: TestFixtures.secondFolderID)

        #expect(moved)
        #expect(repository.snapshot.folderContents[TestFixtures.folderID]?.contains(TestFixtures.meetingID) == false)
        #expect(repository.snapshot.folderContents[TestFixtures.secondFolderID]?.contains(TestFixtures.meetingID) == true)
    }

    @Test
    func movingMeetingRejectsMissingFolder() {
        let repository = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot())
        let original = repository.snapshot

        let moved = repository.moveMeeting(id: TestFixtures.meetingID, to: UUID())

        #expect(!moved)
        #expect(repository.snapshot == original)
    }

    @Test
    func folderNamesAreTrimmedAndWhitespaceNamesAreRejected() throws {
        let repository = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot())

        #expect(!repository.renameFolder(id: TestFixtures.folderID, name: "   \n"))
        #expect(repository.renameFolder(id: TestFixtures.folderID, name: "  Planning  "))

        let folder = try #require(repository.snapshot.folders.first { $0.id == TestFixtures.folderID })
        #expect(folder.name == "Planning")
    }

    @Test
    func deletingFolderPreservesMeetingsAndDropsMemberships() {
        let repository = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot())

        #expect(repository.deleteFolder(id: TestFixtures.folderID))
        #expect(repository.snapshot.meetings.map(\.id) == [TestFixtures.meetingID])
        #expect(repository.snapshot.folderContents[TestFixtures.folderID] == nil)
    }

    @Test func countsFollowMoveDeleteAndRestore() {
        let repository = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot())
        #expect(repository.snapshot.folderMeetingCount(id: TestFixtures.folderID) == 1)
        #expect(repository.moveMeeting(id: TestFixtures.meetingID, to: TestFixtures.secondFolderID))
        #expect(repository.snapshot.folderMeetingCount(id: TestFixtures.folderID) == 0)
        #expect(repository.snapshot.folderMeetingCount(id: TestFixtures.secondFolderID) == 1)
        #expect(repository.deleteMeeting(id: TestFixtures.meetingID) != nil)
        #expect(repository.snapshot.folderMeetingCount(id: TestFixtures.secondFolderID) == 0)
        #expect(repository.restoreMeeting(id: TestFixtures.meetingID))
        #expect(repository.undoAction == nil)
        #expect(repository.snapshot.folderMeetingCount(id: TestFixtures.secondFolderID) == 1)
    }

    @Test func legacyOverlapUsesFirstFolderAndDropsUnknownMembers() {
        var snapshot = TestFixtures.snapshot()
        snapshot.folderContents[TestFixtures.secondFolderID] = [TestFixtures.meetingID, UUID()]
        let repository = InMemoryMeetingLibraryRepository(snapshot: snapshot)
        #expect(repository.snapshot.folderMeetingCount(id: TestFixtures.folderID) == 1)
        #expect(repository.snapshot.folderContents[TestFixtures.secondFolderID]?.isEmpty == true)
    }

    @Test func duplicateNamesAreRejectedAndErrorsClearAfterSuccess() {
        let repository = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot())
        let name = repository.snapshot.folders[0].name
        #expect(repository.createFolder(name: "  " + name.uppercased() + "  ", detail: "", accent: .beige) == nil)
        #expect(repository.lastError == .duplicateFolderName)
        #expect(repository.renameFolder(id: TestFixtures.folderID, name: "New name"))
        #expect(repository.lastError == nil)
    }

    @Test func restoreFallsBackToUnfiledWhenFolderWasDeleted() {
        let repository = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot())
        #expect(repository.deleteMeeting(id: TestFixtures.meetingID) != nil)
        #expect(repository.deleteFolder(id: TestFixtures.folderID))
        #expect(repository.restoreMeeting(id: TestFixtures.meetingID))
        #expect(repository.snapshot.meetings.count == 1)
        #expect(repository.snapshot.folderContents.values.allSatisfy { !$0.contains(TestFixtures.meetingID) })
    }

    @Test func undoMovePreservesSubsequentTitleEdit() {
        let repository = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot())
        #expect(repository.moveMeeting(id: TestFixtures.meetingID, to: TestFixtures.secondFolderID))
        #expect(repository.renameMeeting(id: TestFixtures.meetingID, title: "Changed after move"))
        #expect(repository.undoLastOperation())
        #expect(repository.snapshot.folderMeetingCount(id: TestFixtures.folderID) == 1)
        #expect(repository.snapshot.meetings[0].title == "Changed after move")
        #expect(!repository.undoLastOperation())
    }

    @Test func undoFolderDeletionRestoresMemberships() {
        let repository = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot())
        #expect(repository.deleteFolder(id: TestFixtures.folderID))
        #expect(repository.undoLastOperation())
        #expect(repository.snapshot.folderMeetingCount(id: TestFixtures.folderID) == 1)
    }

    @Test func expirationAndPermanentDeletionCannotBeRestored() {
        var currentDate = Date(timeIntervalSince1970: 1_000)
        let repository = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot(), now: { currentDate })
        #expect(repository.deleteMeeting(id: TestFixtures.meetingID) != nil)
        currentDate = currentDate.addingTimeInterval(8)
        #expect(repository.undoAction == nil)
        #expect(!repository.undoLastOperation())
        currentDate = currentDate.addingTimeInterval(30 * 24 * 60 * 60)
        repository.purgeExpiredMeetings()
        #expect(repository.snapshot.recentlyDeleted.isEmpty)
        #expect(!repository.restoreMeeting(id: TestFixtures.meetingID))

        let second = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot())
        #expect(second.deleteMeeting(id: TestFixtures.meetingID) != nil)
        #expect(second.permanentlyDeleteMeeting(id: TestFixtures.meetingID))
        #expect(second.snapshot.deletionMetadata.isEmpty)
        #expect(second.undoAction == nil)
        #expect(!second.restoreMeeting(id: TestFixtures.meetingID))
    }

    @Test func undoRemovalAndDeletionPreserveMeetingContents() {
        let repository = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot())
        #expect(repository.removeMeeting(id: TestFixtures.meetingID, from: TestFixtures.folderID))
        #expect(repository.snapshot.folderMeetingCount(id: TestFixtures.folderID) == 0)
        #expect(repository.undoLastOperation())
        let original = repository.snapshot.meetings[0]
        #expect(repository.deleteMeeting(id: original.id) == original)
        #expect(repository.undoLastOperation())
        #expect(repository.snapshot.meetings[0] == original)
        #expect(repository.snapshot.folderMeetingCount(id: TestFixtures.folderID) == 1)
        #expect(repository.snapshot.deletionMetadata.isEmpty)
    }

    @Test func folderUndoDoesNotCreateDuplicateNames() {
        let repository = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot())
        let name = repository.snapshot.folders[0].name
        #expect(repository.deleteFolder(id: TestFixtures.folderID))
        #expect(repository.createFolder(name: name, detail: "", accent: .beige) != nil)
        #expect(!repository.undoLastOperation())
        #expect(repository.lastError == .undoConflict)
        #expect(repository.snapshot.folders.filter { $0.name == name }.count == 1)
    }
}
