import Foundation
import Testing
@testable import Peach

@MainActor
struct AppRouterTests {
    @Test
    func recordingRouteIsNotDuplicatedAndMinimizeReturnsHome() {
        let router = AppRouter()

        router.showRecording()
        router.showRecording()
        #expect(router.path == [.record])

        router.returnHome()
        #expect(router.path.isEmpty)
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
    func recordingFromAnotherTabUsesOneSharedRecordingDestination() {
        let router = AppRouter()
        let folderID = UUID()
        router.selectedTab = .folders
        router.showFolder(id: folderID)
        router.showRecording()
        router.selectedTab = .search
        router.showRecording()

        #expect(router.selectedTab == .meetings)
        #expect(router.path == [.record])
        #expect(router.path(for: .folders) == [.folder(folderID)])
        #expect(router.path(for: .search).isEmpty)
        router.returnHome()
        #expect(router.selectedTab == .meetings)
        #expect(router.path.isEmpty)
    }

    @Test
    func folderDetailStaysAtRootWhenReturningFromAMeeting() {
        let router = AppRouter()
        let folderID = UUID()
        let meetingID = UUID()
        router.showFolder(id: folderID)
        #expect(router.navigationPath(for: .folders).isEmpty)

        router.showMeeting(id: meetingID)
        #expect(router.navigationPath(for: .folders) == [.meeting(meetingID)])
        router.setNavigationPath([], for: .folders)
        #expect(router.path == [.folder(folderID)])

        router.setPath([], for: .folders)
        #expect(router.path.isEmpty)
        #expect(router.navigationPath(for: .folders).isEmpty)
    }
}
