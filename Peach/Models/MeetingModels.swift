import Foundation

nonisolated struct MeetingAttachment: Identifiable, Equatable, Sendable, Codable {
    let id: UUID
    var name: String
    var kind: String
    var symbol: String
    var fileName: String? = nil

    init(id: UUID = UUID(), name: String, kind: String, symbol: String) {
        self.id = id
        self.name = name
        self.kind = kind
        self.symbol = symbol
    }
}

nonisolated struct TranscriptSegment: Identifiable, Equatable, Sendable, Codable {
    let id: UUID
    var startSeconds: Double?
    var endSeconds: Double?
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

nonisolated struct MeetingActionItem: Identifiable, Equatable, Sendable, Codable {
    let id: UUID
    var title: String
    var sourceIDs: [UUID]?
    var deadline: String?
    var owner: String
    var isComplete: Bool

    init(id: UUID = UUID(), title: String, owner: String, isComplete: Bool) {
        self.id = id
        self.title = title
        self.owner = owner
        self.isComplete = isComplete
    }
}

nonisolated struct Meeting: Identifiable, Equatable, Sendable, Codable {
    let id: UUID
    var title: String
    private var dateText: String
    private var durationText: String
    var ai: MeetingAI?
    var recordedAt: Date? = nil
    var durationSeconds: TimeInterval? = nil
    var audioFileNames: [String] = []

    var date: String {
        get { recordedAt?.formatted(date: .abbreviated, time: .shortened) ?? dateText }
        set { dateText = newValue }
    }
    var duration: String {
        get { durationSeconds.map { mockRecordingTime($0) } ?? durationText }
        set { durationText = newValue }
    }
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
        self.dateText = date
        self.durationText = duration
        self.summary = summary
        self.personalNotes = personalNotes
        self.isPinned = isPinned
        self.attachments = attachments
        self.transcript = transcript
        self.actionItems = actionItems
    }
}

nonisolated enum FolderAccent: Equatable, Sendable, Codable {
    case brown
    case beige
    case black
}

nonisolated struct MeetingFolder: Identifiable, Equatable, Sendable, Codable {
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

nonisolated enum MeetingProcessingPhase: Equatable, Sendable, Codable {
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

nonisolated struct MeetingLibrarySnapshot: Equatable, Sendable, Codable {
    var meetings: [Meeting]
    var folders: [MeetingFolder]
    var folderContents: [UUID: Set<UUID>]
    var recentlyDeleted: [Meeting]
    var deletionMetadata: [UUID: MeetingDeletionMetadata] = [:]
    var conversations: [MeetingConversation]? = nil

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

nonisolated func mockRecordingTime(_ duration: TimeInterval) -> String {
    let totalSeconds = max(0, Int(duration.rounded(.down)))
    let hours = totalSeconds / 3_600
    let minutes = (totalSeconds % 3_600) / 60
    let seconds = totalSeconds % 60

    if hours > 0 {
        return "\(hours):\(minutes.formatted(.number.precision(.integerLength(2)))):\(seconds.formatted(.number.precision(.integerLength(2))))"
    }

    return "\(minutes.formatted(.number.precision(.integerLength(2)))):\(seconds.formatted(.number.precision(.integerLength(2))))"
}

nonisolated struct MeetingDeletionMetadata: Equatable, Sendable, Codable {
    var deletedAt: Date
    var originalFolderID: UUID?
}

nonisolated struct LibraryUndoAction: Equatable, Sendable, Codable, Identifiable {
    let id: UUID
    let message: String
    let expiresAt: Date
}

nonisolated enum LibraryOperationError: Error, LocalizedError, Equatable, Sendable, Codable {
    case blankFolderName, duplicateFolderName, blankMeetingTitle, meetingNotFound, folderNotFound
    case duplicateMeeting, duplicateAttachment, membershipNotFound, undoUnavailable, undoConflict
    case storageFailure(String)

    var errorDescription: String? {
        switch self {
        case .storageFailure(let message): "Couldn’t save your changes. \(message)"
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


nonisolated struct RecordingDraft: Codable, Equatable, Sendable, Identifiable {
    var id: UUID
    var startedAt: Date
    var title: String
    var notes: String
    var attachments: [MeetingAttachment]
    var audioFileNames: [String]
    var duration: TimeInterval
}


extension Meeting {
    var exportText: String {
        var sections = [title, "\(date) · \(duration)", "Notes\n" + personalNotes]
        if !summary.isEmpty { sections.append("Summary\n" + summary) }
        if !actionItems.isEmpty { sections.append("Action items\n" + actionItems.map { "[\($0.isComplete ? "x" : " ")] \($0.title) — \($0.owner)" }.joined(separator: "\n")) }
        if !transcript.isEmpty { sections.append("Transcript\n" + transcript.map { "\($0.timestamp) \($0.speaker): \($0.text)" }.joined(separator: "\n")) }
        return sections.joined(separator: "\n\n")
    }
}

nonisolated enum MeetingSectionEdit {
    case summary(String)
    case actions([MeetingActionItem])
    case transcript([TranscriptSegment])
    case decisions([MeetingDecision])
}
