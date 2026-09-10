import Foundation
import CryptoKit

nonisolated enum ChatScope: Codable, Equatable, Sendable {
    case allMeetings
    case meeting(UUID)
    func includes(_ id: UUID) -> Bool { if case .meeting(let selected) = self { return selected == id }; return true }
}
nonisolated enum ChatResponseStatus: String, Codable, Sendable {
    case pending, complete, interrupted, failed
}
nonisolated struct ChatSource: Codable, Equatable, Sendable, Identifiable {
    var id: String
    var meetingID: UUID
    var meetingTitle: String
    var section: String
    var passageID: UUID?
    var timestamp: String?
    var text: String
    var revision: String
    var label: String { meetingTitle + " · " + section + (timestamp.map { " · " + $0 } ?? "") }
    static func revision(of text: String) -> String { SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined() }
}
nonisolated struct ChatMessage: Codable, Equatable, Sendable, Identifiable {
    var id = UUID()
    var isUser: Bool
    var text: String
    var createdAt = Date()
    var status: ChatResponseStatus = .complete
    var sources: [ChatSource] = []
    var notice: String?
}
nonisolated struct MeetingConversation: Codable, Equatable, Sendable, Identifiable {
    var id = UUID()
    var scope: ChatScope
    var createdAt = Date()
    var updatedAt = Date()
    var messages: [ChatMessage] = []
    var title: String { messages.first(where: \.isUser).map { String($0.text.prefix(60)) } ?? "New chat" }
}
nonisolated enum ChatEvent: Sendable {
    case stage(String)
    case text(String)
    case complete(String, [ChatSource], String?)
}
nonisolated struct ChatRequest: Sendable {
    var question: String
    var history: [ChatMessage]
    var scope: ChatScope
    var meetings: [Meeting]
    var now = Date()
    var modelDirectory: URL? = nil
}
nonisolated protocol MeetingChatService: Sendable {
    func respond(_ request: ChatRequest, emit: @escaping @Sendable (ChatEvent) async throws -> Void) async throws
    func release() async
    func updateLibrary(_ meetings: [Meeting]) async throws
    func prepareLibrary(_ meetings: [Meeting]) async throws
}

extension MeetingChatService {
    nonisolated func updateLibrary(_ meetings: [Meeting]) async throws {}
    nonisolated func prepareLibrary(_ meetings: [Meeting]) async throws {}
}

/// Only content used as evidence invalidates an answer; pinning and AI stage updates do not.
nonisolated struct ChatMeetingRevision: Equatable, Sendable {
    var id: UUID
    var title: String
    var summary: String
    var notes: String
    var transcript: [TranscriptSegment]
    var actions: [MeetingActionItem]
    var decisions: [MeetingDecision]
    var recordedAt: Date?
    var legacyDate: String
    init(_ meeting: Meeting) {
        id = meeting.id; title = meeting.title; summary = meeting.summary; notes = meeting.personalNotes
        transcript = meeting.transcript; actions = meeting.actionItems; decisions = meeting.ai?.decisions ?? []
        recordedAt = meeting.recordedAt; legacyDate = meeting.date
    }
}
