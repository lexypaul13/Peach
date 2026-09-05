import Foundation

struct MeetingAttachment: Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    var kind: String
    var symbol: String

    init(id: UUID = UUID(), name: String, kind: String, symbol: String) {
        self.id = id
        self.name = name
        self.kind = kind
        self.symbol = symbol
    }
}

struct TranscriptSegment: Identifiable, Equatable, Sendable {
    let id: UUID
    var speaker: String
    var timestamp: String
    var text: String

    init(id: UUID = UUID(), speaker: String, timestamp: String, text: String) {
        self.id = id
        self.speaker = speaker
        self.timestamp = timestamp
        self.text = text
    }
}

struct MeetingActionItem: Identifiable, Equatable, Sendable {
    let id: UUID
    var title: String
    var owner: String
    var isComplete: Bool

    init(id: UUID = UUID(), title: String, owner: String, isComplete: Bool) {
        self.id = id
        self.title = title
        self.owner = owner
        self.isComplete = isComplete
    }
}

struct Meeting: Identifiable, Equatable, Sendable {
    let id: UUID
    var title: String
    var date: String
    var duration: String
    var summary: String
    var personalNotes: String
    var isPinned: Bool
    var attachments: [MeetingAttachment]
    var transcript: [TranscriptSegment]
    var actionItems: [MeetingActionItem]

    init(
        id: UUID = UUID(),
        title: String,
        date: String,
        duration: String,
        summary: String,
        personalNotes: String,
        isPinned: Bool,
        attachments: [MeetingAttachment],
        transcript: [TranscriptSegment],
        actionItems: [MeetingActionItem]
    ) {
        self.id = id
        self.title = title
        self.date = date
        self.duration = duration
        self.summary = summary
        self.personalNotes = personalNotes
        self.isPinned = isPinned
        self.attachments = attachments
        self.transcript = transcript
        self.actionItems = actionItems
    }
}

enum FolderAccent: Equatable, Sendable {
    case brown
    case beige
    case black
}

struct MeetingFolder: Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    var detail: String
    var accent: FolderAccent

    init(
        id: UUID = UUID(),
        name: String,
        detail: String,
        accent: FolderAccent
    ) {
        self.id = id
        self.name = name
        self.detail = detail
        self.accent = accent
    }
}

enum MeetingProcessingPhase: Equatable, Sendable {
    case transcribing
    case summarizing
    case extractingActions
    case complete

    var title: String {
        switch self {
        case .transcribing: "Transcribing locally"
        case .summarizing: "Writing your summary"
        case .extractingActions: "Finding action items"
        case .complete: "Meeting ready"
        }
    }

    var detail: String {
        switch self {
        case .transcribing: "Turning the conversation into a searchable transcript."
        case .summarizing: "Pulling the strongest themes from the discussion."
        case .extractingActions: "Separating concrete next steps from general ideas."
        case .complete: "The mock transcript, summary, and actions are available."
        }
    }

    var step: Int {
        switch self {
        case .transcribing: 1
        case .summarizing: 2
        case .extractingActions: 3
        case .complete: 4
        }
    }

    var revealsTranscript: Bool { self != .transcribing }
    var revealsSummary: Bool { self == .extractingActions || self == .complete }
    var revealsActions: Bool { self == .complete }
}

struct MeetingLibrarySnapshot: Equatable, Sendable {
    var meetings: [Meeting]
    var folders: [MeetingFolder]
    var folderContents: [UUID: Set<UUID>]
    var recentlyDeleted: [Meeting]
    var deletionMetadata: [UUID: MeetingDeletionMetadata] = [:]

    func folderMeetingCount(id: UUID) -> Int {
        let activeIDs = Set(meetings.map(\.id))
        return (folderContents[id] ?? []).intersection(activeIDs).count
    }

    var pinnedMeetingIDs: Set<UUID> {
        Set(meetings.lazy.filter(\.isPinned).map(\.id))
    }

    static let empty = MeetingLibrarySnapshot(
        meetings: [],
        folders: [],
        folderContents: [:],
        recentlyDeleted: []
    )
}

func mockRecordingTime(_ duration: TimeInterval) -> String {
    let totalSeconds = max(0, Int(duration.rounded(.down)))
    let hours = totalSeconds / 3_600
    let minutes = (totalSeconds % 3_600) / 60
    let seconds = totalSeconds % 60

    if hours > 0 {
        return "\(hours):\(minutes.formatted(.number.precision(.integerLength(2)))):\(seconds.formatted(.number.precision(.integerLength(2))))"
    }

    return "\(minutes.formatted(.number.precision(.integerLength(2)))):\(seconds.formatted(.number.precision(.integerLength(2))))"
}

struct MeetingDeletionMetadata: Equatable, Sendable {
    var deletedAt: Date
    var originalFolderID: UUID?
}

struct LibraryUndoAction: Equatable, Sendable, Identifiable {
    let id: UUID
    let message: String
    let expiresAt: Date
}

enum LibraryOperationError: Error, LocalizedError, Equatable, Sendable {
    case blankFolderName, duplicateFolderName, blankMeetingTitle, meetingNotFound, folderNotFound
    case duplicateMeeting, duplicateAttachment, membershipNotFound, undoUnavailable, undoConflict

    var errorDescription: String? {
        switch self {
        case .blankFolderName: "Enter a folder name."
        case .duplicateFolderName: "A folder with that name already exists."
        case .blankMeetingTitle: "Enter a meeting title."
        case .meetingNotFound: "This meeting is no longer available."
        case .folderNotFound: "This folder is no longer available."
        case .duplicateMeeting: "This meeting is already in your library."
        case .duplicateAttachment: "This attachment is already in the meeting."
        case .membershipNotFound: "This meeting is no longer in that folder."
        case .undoUnavailable: "This action can no longer be undone."
        case .undoConflict: "This action cannot be undone because the library has changed."
        }
    }
}
