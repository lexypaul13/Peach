import Foundation
import Testing
@testable import Peach

@MainActor
struct PeachAppViewModelTests {
    @Test
    func recordReopensTheExistingSession() throws {
        let viewModel = makeViewModel()

        viewModel.openRecording()
        let firstID = try #require(viewModel.activeRecording?.id)
        viewModel.minimizeRecording()
        viewModel.openRecording()

        #expect(viewModel.activeRecording?.id == firstID)
        #expect(viewModel.router.path.isEmpty)
        #expect(viewModel.router.isRecordingPresented)
    }

    @Test
    func finishTrimsInputSavesOnceAndCompletesMockProcessing() async throws {
        let clock = MutableDateProvider()
        let viewModel = makeViewModel(clock: clock)
        viewModel.openRecording()
        let recording = try #require(viewModel.activeRecording)
        recording.notes = "  Decisions and next steps  \n"
        clock.advance(by: 61)

        viewModel.finishRecording(recording)
        let meeting = try #require(viewModel.meetings.first)
        await viewModel.waitForProcessing(meetingID: meeting.id)
        let completedMeeting = try #require(viewModel.meetings.first { $0.id == meeting.id })

        #expect(viewModel.activeRecording == nil)
        #expect(viewModel.meetings.count == 2)
        #expect(completedMeeting.duration == "2 MIN")
        #expect(completedMeeting.personalNotes == "Decisions and next steps")
        #expect(completedMeeting.title == "Product direction working session")
        #expect(viewModel.processingPhases[meeting.id] == .complete)
        #expect(viewModel.router.path.isEmpty)
        #expect(viewModel.router.isRecordingPresented)
        #expect(viewModel.router.completedRecordingMeetingID == meeting.id)
        viewModel.finishRecording(recording)
        #expect(viewModel.meetings.count == 2)
    }

    @Test
    func finishingAMinimizedRecordingOpensItsSavedMeeting() throws {
        let viewModel = makeViewModel()
        viewModel.openRecording()
        let recording = try #require(viewModel.activeRecording)
        viewModel.minimizeRecording()
        viewModel.router.recordingSheetDidDismiss()

        viewModel.finishRecording(recording)

        let meeting = try #require(viewModel.meetings.first)
        #expect(viewModel.activeRecording == nil)
        #expect(viewModel.router.isRecordingPresented == false)
        #expect(viewModel.router.path == [.meeting(meeting.id)])
    }

    @Test
    func aUserTitleIsPreservedAfterProcessing() async throws {
        let viewModel = makeViewModel()
        viewModel.openRecording()
        let recording = try #require(viewModel.activeRecording)
        recording.title = "  Launch planning  "

        viewModel.finishRecording(recording)
        let meetingID = try #require(viewModel.meetings.first?.id)
        await viewModel.waitForProcessing(meetingID: meetingID)

        #expect(viewModel.meetings.first?.title == "Launch planning")
    }

    @Test(arguments: [0.0, 59.0, 60.0, 61.0])
    func meetingDurationRoundsUpWithAMinimumOfOneMinute(elapsed: TimeInterval) {
        let expected = elapsed > 60 ? "2 MIN" : "1 MIN"
        #expect(PeachAppViewModel.meetingDuration(elapsed) == expected)
    }

    @Test
    func deletingMeetingCleansPinMembershipAndProcessingState() {
        var snapshot = TestFixtures.snapshot()
        snapshot.meetings[0].isPinned = true
        let viewModel = makeViewModel(snapshot: snapshot)

        viewModel.deleteMeeting(TestFixtures.meetingID)

        #expect(viewModel.meetings.isEmpty)
        #expect(viewModel.pinnedMeetingIDs.isEmpty)
        #expect(viewModel.folderContents[TestFixtures.folderID]?.isEmpty == true)
        #expect(viewModel.recentlyDeleted.first?.id == TestFixtures.meetingID)
    }

    @Test
    func validationErrorsKeepExistingNamesAndInvalidMovesReportFeedback() {
        let viewModel = makeViewModel()
        #expect(viewModel.createFolder("  ", detail: "") != nil)
        #expect(viewModel.renameFolder(TestFixtures.folderID, " ") != nil)
        #expect(viewModel.renameMeeting(TestFixtures.meetingID, " ") != nil)
        #expect(viewModel.folder(id: TestFixtures.folderID)?.name == "Product")
        #expect(viewModel.meeting(id: TestFixtures.meetingID)?.title == "Design review")

        viewModel.moveMeeting(TestFixtures.meetingID, UUID())
        #expect(viewModel.operationError != nil)
        #expect(viewModel.meetings(in: TestFixtures.folderID).count == 1)
        viewModel.dismissOperationError()
        #expect(viewModel.operationError == nil)
    }

    @Test
    func restoringDeletedMeetingRestoresMembershipAndCounts() {
        let viewModel = makeViewModel()
        viewModel.deleteMeeting(TestFixtures.meetingID)
        #expect(viewModel.library.folderMeetingCount(id: TestFixtures.folderID) == 0)
        #expect(viewModel.undoMessage != nil)

        viewModel.restoreMeeting(TestFixtures.meetingID)
        #expect(viewModel.recentlyDeleted.isEmpty)
        #expect(viewModel.library.folderMeetingCount(id: TestFixtures.folderID) == 1)
        #expect(viewModel.meeting(id: TestFixtures.meetingID) != nil)
    }

    @Test
    func undoingFolderDeletionPreservesLaterMeetingTitle() {
        let viewModel = makeViewModel()
        viewModel.deleteFolder(TestFixtures.folderID)
        viewModel.renameMeeting(TestFixtures.meetingID, "New title")
        viewModel.undoLastOperation()

        #expect(viewModel.folder(id: TestFixtures.folderID) != nil)
        #expect(viewModel.meetings(in: TestFixtures.folderID).count == 1)
        #expect(viewModel.meeting(id: TestFixtures.meetingID)?.title == "New title")
    }

    @Test
    func deletingThenUndoingProcessingMeetingPreservesUserRename() async throws {
        let viewModel = makeViewModel()
        viewModel.openRecording()
        let recording = try #require(viewModel.activeRecording)
        viewModel.finishRecording(recording)
        let id = try #require(viewModel.meetings.first?.id)
        viewModel.deleteMeeting(id)
        viewModel.undoLastOperation()
        viewModel.renameMeeting(id, "User's restored meeting")
        await viewModel.waitForProcessing(meetingID: id)

        #expect(viewModel.meeting(id: id)?.title == "User's restored meeting")
        #expect(viewModel.processingPhases[id] == .complete)
        #expect(viewModel.recentlyDeleted.isEmpty)
    }

    @Test
    func permanentDeletionRemovesRestoreOption() {
        let viewModel = makeViewModel()
        viewModel.deleteMeeting(TestFixtures.meetingID)
        viewModel.permanentlyDeleteMeeting(TestFixtures.meetingID)
        #expect(viewModel.recentlyDeleted.isEmpty)
        viewModel.restoreMeeting(TestFixtures.meetingID)
        #expect(viewModel.operationError != nil)
        #expect(viewModel.meeting(id: TestFixtures.meetingID) == nil)
    }

    @Test
    func restoreAtExpiryRefreshesTrashAndShowsFailure() {
        let clock = MutableDateProvider()
        let viewModel = makeViewModel(clock: clock)
        viewModel.deleteMeeting(TestFixtures.meetingID)
        #expect(viewModel.daysRemainingToRestore(TestFixtures.meetingID) == 30)
        clock.advance(by: 30 * 24 * 60 * 60)
        viewModel.restoreMeeting(TestFixtures.meetingID)
        #expect(viewModel.operationError != nil)
        #expect(viewModel.recentlyDeleted.isEmpty)
        #expect(viewModel.meeting(id: TestFixtures.meetingID) == nil)
        #expect(viewModel.undoMessage == nil)
    }

    private func makeViewModel(
        snapshot: MeetingLibrarySnapshot? = nil,
        clock: MutableDateProvider? = nil
    ) -> PeachAppViewModel {
        let clock = clock ?? MutableDateProvider()
        return PeachAppViewModel(
            repository: InMemoryMeetingLibraryRepository(
                snapshot: snapshot ?? TestFixtures.snapshot(),
                now: { clock.now }
            ),
            processor: ImmediateMeetingProcessor(),
            dateProvider: clock
        )
    }
}
