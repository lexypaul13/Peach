import Foundation

enum AssistantEntryMode: Equatable, Sendable {
    case typing
    case listening
}

enum AssistantRole: Equatable, Sendable {
    case user
    case assistant
}

struct AssistantMessage: Identifiable, Equatable, Sendable {
    let id: UUID
    let role: AssistantRole
    let text: String

    init(id: UUID = UUID(), role: AssistantRole, text: String) {
        self.id = id
        self.role = role
        self.text = text
    }
}

enum AssistantConversationPhase: Equatable, Sendable {
    case idle
    case listening
    case thinking
    case speaking

    var accessibilityDescription: String {
        switch self {
        case .idle: "Ready"
        case .listening: "Listening"
        case .thinking: "Thinking"
        case .speaking: "Answering"
        }
    }
}
