#if DEBUG
import SwiftUI

/// Exercises the live chat presentation with an isolated, disposable library.
struct ChatFeedbackPreviewHost: View {
    @State private var model: MeetingChatViewModel
    private let exporter: any ConversationExporting

    init() {
        exporter = ProcessInfo.processInfo.arguments.contains("--chat-export-failure")
            ? RetryExportPreviewService() : LocalConversationExporter()
        let missingEvidence = ProcessInfo.processInfo.arguments.contains("--chat-feedback-no-evidence")
        let meeting = Meeting(
            title: "Recording flow review", date: "Today", duration: "12 min",
            summary: "The team agreed to keep recording feedback visible and make the chat easier to read.",
            personalNotes: "", isPinned: false, attachments: [], transcript: [], actionItems: []
        )
        let conversation = MeetingConversation(scope: .allMeetings, messages: [
            ChatMessage(isUser: true, text: "What did we agree on in the recording flow review?"),
            ChatMessage(
                isUser: false,
                text: missingEvidence
                    ? "No evidence is available regarding the arrest of the individuals involved in the Japanese train massacre."
                    : "The team discussed recording feedback, but this unfinished answer has not been verified.",
                status: .failed,
                notice: "Peach couldn’t verify the answer’s sources. Try a more specific question or retry."
            )
        ])
        let repository = InMemoryMeetingLibraryRepository(snapshot: MeetingLibrarySnapshot(
            meetings: [meeting], folders: [], folderContents: [:], recentlyDeleted: [],
            conversations: [conversation]
        ))
        let service = ChatFeedbackPreviewService(
            slow: ProcessInfo.processInfo.arguments.contains("--chat-feedback-slow")
        )
        let model = MeetingChatViewModel(repository: repository, service: service)
        model.select(conversation)
        _model = State(initialValue: model)
    }

    var body: some View {
        MeetingChatView(model: model, dismiss: {}, exporter: exporter)
            .dynamicTypeSize(ProcessInfo.processInfo.arguments.contains("--chat-large-text") ? .accessibility3 : .large)
            .onDisappear { model.stop() }
    }
}

private actor RetryExportPreviewService: ConversationExporting {
    private var shouldFail = true
    func export(_ snapshot: ConversationExportSnapshot, format: ConversationExportFormat) async throws -> URL {
        if shouldFail {
            shouldFail = false
            try await Task.sleep(for: .milliseconds(500))
            throw ConversationExportError.rendering
        }
        return try await LocalConversationExporter().export(snapshot, format: format)
    }
}

/// Delays are intentional: UI tests can observe a real pending reply, then stop or finish it.
nonisolated private struct ChatFeedbackPreviewService: MeetingChatService {
    let slow: Bool

    func release() async {}

    func respond(
        _ request: ChatRequest,
        emit: @escaping @Sendable (ChatEvent) async throws -> Void
    ) async throws {
        try await emit(.stage("Finding relevant notes"))
        try await Task.sleep(for: .milliseconds(900))
        try await emit(.stage("Loading AI"))
        try await Task.sleep(for: .milliseconds(900))
        try await emit(.stage("Writing answer"))

        let fragments = [
            "The team agreed",
            " to keep recording feedback visible",
            " and make the chat easier to read.",
            " [s1]"
        ]
        var text = ""
        for fragment in fragments {
            try Task.checkCancellation()
            text += fragment
            try await emit(.text(text))
            try await Task.sleep(for: .milliseconds(slow ? 4_000 : 700))
        }
        let sources = MeetingChatIndex.sources(for: request.meetings)
            .filter { $0.section == "Summary" }
        try Task.checkCancellation()
        try await emit(.complete(text, Array(sources.prefix(1)), nil))
    }
}
#endif
