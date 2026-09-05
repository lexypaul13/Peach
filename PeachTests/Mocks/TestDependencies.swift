import Foundation
@testable import Peach

@MainActor
final class MutableDateProvider: DateProviding {
    var now: Date

    init(now: Date = Date(timeIntervalSince1970: 1_000)) {
        self.now = now
    }

    func advance(by interval: TimeInterval) {
        now = now.addingTimeInterval(interval)
    }
}

@MainActor
final class ImmediateMeetingProcessor: MeetingProcessingProtocol {
    let phases: [MeetingProcessingPhase] = [
        .transcribing,
        .summarizing,
        .extractingActions,
        .complete
    ]

    func waitForNextPhase() async throws { }
}

enum TestFixtures {
    static let meetingID = UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!
    static let folderID = UUID(uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB")!
    static let secondFolderID = UUID(uuidString: "CCCCCCCC-CCCC-CCCC-CCCC-CCCCCCCCCCCC")!

    static func meeting(
        id: UUID = meetingID,
        title: String = "Design review",
        isPinned: Bool = false
    ) -> Meeting {
        Meeting(
            id: id,
            title: title,
            date: "TODAY",
            duration: "10 MIN",
            summary: "Summary",
            personalNotes: "Notes",
            isPinned: isPinned,
            attachments: [],
            transcript: [],
            actionItems: []
        )
    }

    static func folder(id: UUID = folderID, name: String = "Product") -> MeetingFolder {
        MeetingFolder(
            id: id,
            name: name,
            detail: "TEST",
            accent: .beige
        )
    }

    static func snapshot() -> MeetingLibrarySnapshot {
        MeetingLibrarySnapshot(
            meetings: [meeting()],
            folders: [folder(), folder(id: secondFolderID, name: "Research")],
            folderContents: [folderID: [meetingID], secondFolderID: []],
            recentlyDeleted: []
        )
    }
}
