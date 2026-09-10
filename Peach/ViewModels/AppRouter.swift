import Foundation
import Observation

enum PeachAppTab: Hashable {
    case meetings
    case folders
    case search
}

enum PeachAppRoute: Hashable {
    case settings
    case recentlyDeleted
    case search
    case meeting(UUID)
    case folder(UUID)
}

enum AppOverlay: Equatable {
    case folderDrawer
    case assistant(AssistantEntryMode)
}

@MainActor
protocol NavigationRouting: AnyObject {
    func showRecording()
    func showSearch()
    func showMeeting(id: UUID, replacingPath: Bool)
    func showFolder(id: UUID, replacingPath: Bool)
    func goBack()
    func returnHome()
    func presentFolderDrawer()
    func dismissFolderDrawer()
    func presentAssistant(mode: AssistantEntryMode)
    func dismissAssistant()
}

@MainActor
@Observable
final class AppRouter: NavigationRouting {
    var selectedTab: PeachAppTab = .meetings
    private var tabPaths: [PeachAppTab: [PeachAppRoute]] = [:]

    var path: [PeachAppRoute] {
        get { path(for: selectedTab) }
        set { setPath(newValue, for: selectedTab) }
    }

    func path(for tab: PeachAppTab) -> [PeachAppRoute] {
        tabPaths[tab, default: []]
    }

    func setPath(_ path: [PeachAppRoute], for tab: PeachAppTab) {
        tabPaths[tab] = path
    }
    // Folder details crossfade at the tab root; deeper meeting screens use the stack.
    func navigationPath(for tab: PeachAppTab) -> [PeachAppRoute] {
        let path = path(for: tab)
        if tab == .folders, case .folder = path.first {
            return Array(path.dropFirst())
        }
        return path
    }

    func setNavigationPath(_ path: [PeachAppRoute], for tab: PeachAppTab) {
        if tab == .folders, let first = self.path(for: tab).first,
           case .folder = first {
            setPath([first] + path, for: tab)
        } else {
            setPath(path, for: tab)
        }
    }

    private(set) var isRecordingPresented = false
    private(set) var isRecordingDismissing = false
    private(set) var completedRecordingMeetingID: UUID?

    /// Reveal the compact controls only after the sheet finishes closing.
    var canShowRecordingStrip: Bool { !isRecordingPresented && !isRecordingDismissing }

    private(set) var overlay: AppOverlay?

    var isFolderDrawerPresented: Bool { overlay == .folderDrawer }
    var assistantEntryMode: AssistantEntryMode? {
        guard case .assistant(let mode) = overlay else { return nil }
        return mode
    }
    var isAssistantPresented: Bool { assistantEntryMode != nil }

    func showRecording() {
        overlay = nil
        completedRecordingMeetingID = nil
        isRecordingDismissing = false
        isRecordingPresented = true
    }

    func dismissRecording() {
        guard isRecordingPresented else { return }
        isRecordingDismissing = true
        isRecordingPresented = false
    }

    func recordingSheetDidDismiss() {
        guard !isRecordingPresented else { return }
        isRecordingDismissing = false
        completedRecordingMeetingID = nil
    }

    func finishRecording(meetingID: UUID) {
        if isRecordingPresented {
            // Keep the same sheet on screen as capture becomes saved meeting processing.
            completedRecordingMeetingID = meetingID
        } else {
            // The recorder can also finish at its time limit while minimized.
            showMeeting(id: meetingID, replacingPath: true)
        }
    }

    func showSearch() {
        guard path.last != .search else { return }
        path.append(.search)
    }

    func showMeeting(id: UUID, replacingPath: Bool = false) {
        let route = PeachAppRoute.meeting(id)
        guard path.last != route else { return }
        if replacingPath {
            path = [route]
        } else {
            path.append(route)
        }
    }

    func showFolder(id: UUID, replacingPath: Bool = false) {
        let route = PeachAppRoute.folder(id)
        guard path.last != route else { return }
        if isFolderDrawerPresented { overlay = nil }
        if replacingPath {
            path = [route]
        } else {
            path.append(route)
        }
    }

    func goBack() {
        guard !path.isEmpty else { return }
        path.removeLast()
    }

    func returnHome() {
        dismissRecording()
        path = []
        selectedTab = .meetings
        path = []
        overlay = nil
    }

    func presentFolderDrawer() {
        overlay = .folderDrawer
    }

    func dismissFolderDrawer() {
        if isFolderDrawerPresented { overlay = nil }
    }

    func presentAssistant(mode: AssistantEntryMode) {
        overlay = .assistant(mode)
    }

    func dismissAssistant() {
        if isAssistantPresented { overlay = nil }
    }
}
