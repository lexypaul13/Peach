import Foundation

struct LocalMeetingChatService: MeetingChatService {
    let index: MeetingChatIndex
    let model: LocalMeetingGenerator
    func release() async { await model.release() }
    func updateLibrary(_ meetings: [Meeting]) async throws { try await index.update(meetings) }
    func respond(_ request: ChatRequest, emit: @escaping @Sendable (ChatEvent) async throws -> Void) async throws {
        try await emit(.stage("Finding relevant notes"))
        let result = try await index.search(request)
        try Task.checkCancellation()
        if let answer = result.directAnswer {
            try await emit(.complete(answer, result.sources, result.notice))
            return
        }
        guard let directory = request.modelDirectory else { throw AIError.message("Prepare offline AI in Settings to continue.") }
        try await emit(.stage("Loading AI"))
        try await model.answerChat(request, search: result, directory: directory, emit: emit)
        await model.releaseAfterIdle()
    }
}

nonisolated enum ChatCitationValidator {
    static func validate(_ text: String, sources: [ChatSource]) throws -> [ChatSource] {
        let expression = try NSRegularExpression(pattern: #"\[s(\d+)\]"#)
        let matches = expression.matches(in: text, range: NSRange(text.startIndex..., in: text))
        let indices = try matches.map { match -> Int in
            guard let range = Range(match.range(at: 1), in: text), let number = Int(text[range]), sources.indices.contains(number - 1) else {
                throw AIError.message("An answer referenced a source that was not supplied.")
            }
            return number - 1
        }
        guard !indices.isEmpty else { throw AIError.message("The answer did not cite its sources.") }
        for paragraph in text.components(separatedBy: "\n\n") where !paragraph.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard expression.firstMatch(in: paragraph, range: NSRange(paragraph.startIndex..., in: paragraph)) != nil else {
                throw AIError.message("Each answer paragraph needs a source reference.")
            }
        }
        // Keep original numbering so an s3 reference always opens the third supplied source.
        return sources
    }
}
