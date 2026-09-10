import Foundation
import Testing
@testable import Peach

@MainActor
struct AppRouterTests {
    @Test
    func compactRecordingWaitsForDismissalAndHidesOnReopening() {
        let router = AppRouter()
        router.showRecording()
        #expect(router.canShowRecordingStrip == false)
        router.dismissRecording()
        #expect(router.canShowRecordingStrip == false)
        router.recordingSheetDidDismiss()
        #expect(router.canShowRecordingStrip)
        router.showRecording()
        #expect(router.canShowRecordingStrip == false)
    }

    @Test
    func finishingExpandedRecordingKeepsTheSheetAndUnderlyingScreen() {
        let router = AppRouter()
        let meetingID = UUID()
        router.showSearch()
        router.showRecording()
        router.finishRecording(meetingID: meetingID)
        #expect(router.isRecordingPresented)
        #expect(router.completedRecordingMeetingID == meetingID)
        #expect(router.path == [.search])
        #expect(router.canShowRecordingStrip == false)

        router.dismissRecording()
        // Keep content during the native sheet dismissal, then clear it for next time.
        #expect(router.completedRecordingMeetingID == meetingID)
        router.recordingSheetDidDismiss()
        #expect(router.completedRecordingMeetingID == nil)
        #expect(router.path == [.search])
        router.showRecording()
        #expect(router.completedRecordingMeetingID == nil)
    }

    @Test
    func recordingPresentationDoesNotPushARoute() {
        let router = AppRouter()

        router.showRecording()
        router.showRecording()
        #expect(router.path.isEmpty)
        #expect(router.isRecordingPresented)

        router.dismissRecording()
        #expect(router.path.isEmpty)
        #expect(!router.isRecordingPresented)
    }

    @Test
    func openingFolderClosesDrawerAndCanReplacePath() {
        let router = AppRouter()
        router.presentFolderDrawer()
        router.showSearch()

        router.showFolder(id: TestFixtures.folderID, replacingPath: true)

        #expect(router.isFolderDrawerPresented == false)
        #expect(router.path == [.folder(TestFixtures.folderID)])
    }

    @Test
    func assistantPresentationIsIdempotentAndDoesNotChangeNavigation() {
        let router = AppRouter()
        router.showSearch()
        let originalPath = router.path

        router.presentAssistant(mode: .typing)
        router.presentAssistant(mode: .typing)

        #expect(router.isAssistantPresented)
        #expect(router.assistantEntryMode == .typing)
        #expect(router.path == originalPath)

        router.dismissAssistant()

        #expect(router.isAssistantPresented == false)
        #expect(router.path == originalPath)
    }

    @Test
    func presentingAssistantClosesTheFolderDrawerWithoutChangingPath() {
        let router = AppRouter()
        router.presentFolderDrawer()

        router.presentAssistant(mode: .listening)

        #expect(router.isFolderDrawerPresented == false)
        #expect(router.assistantEntryMode == .listening)
        #expect(router.path.isEmpty)
    }

    @Test
    func switchingTabsPreservesIndependentDetailHistories() {
        let router = AppRouter()
        let meetingID = UUID()
        let folderID = UUID()
        router.showMeeting(id: meetingID)
        router.selectedTab = .folders
        router.showFolder(id: folderID)
        router.selectedTab = .search
        router.showMeeting(id: meetingID)
        router.goBack()

        #expect(router.path.isEmpty)
        #expect(router.path(for: .meetings) == [.meeting(meetingID)])
        #expect(router.path(for: .folders) == [.folder(folderID)])
        router.selectedTab = .folders
        #expect(router.path == [.folder(folderID)])
    }

    @Test
    func recordingPreservesTheUnderlyingDestination() {
        let router = AppRouter()
        let folderID = UUID()
        router.showFolder(id: folderID)
        router.showRecording()
        router.showRecording()

        #expect(router.isRecordingPresented)
        #expect(router.path == [.folder(folderID)])
        router.dismissRecording()
        #expect(!router.isRecordingPresented)
        #expect(router.path == [.folder(folderID)])
        router.showRecording()
        router.returnHome()
        #expect(!router.isRecordingPresented)
        #expect(router.path.isEmpty)
    }

    @Test
    func folderDetailStaysAtRootWhenReturningFromAMeeting() {
        let router = AppRouter()
        let folderID = UUID()
        let meetingID = UUID()
        // Folders open as a pushed route on the single stack now that the drawer
        // replaced the Folders tab, so returning from a meeting lands back on
        // folder detail rather than at a separate tab root.
        router.showFolder(id: folderID)
        #expect(router.path == [.folder(folderID)])

        router.showMeeting(id: meetingID)
        #expect(router.path == [.folder(folderID), .meeting(meetingID)])

        router.goBack()
        #expect(router.path == [.folder(folderID)])

        router.goBack()
        #expect(router.path.isEmpty)
    }
}
