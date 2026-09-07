import Foundation

nonisolated struct PreviewMeetingChatService: MeetingChatService {
    func release() async {}
    func respond(_ request: ChatRequest, emit: @escaping @Sendable (ChatEvent) async throws -> Void) async throws {
        try await emit(.stage("Finding relevant notes"))
        let sources = MeetingChatIndex.sources(for: request.meetings.filter { request.scope.includes($0.id) }).filter { $0.section == "Summary" }
        try await emit(.stage("Writing answer"))
        let text = sources.first.map { $0.text + " [s1]" } ?? "There is no saved content in this preview."
        try await emit(.text(text))
        try await emit(.complete(text, Array(sources.prefix(1)), "Preview answer"))
    }
}
