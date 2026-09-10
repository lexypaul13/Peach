import Foundation

nonisolated protocol MeetingChatRetrieving: Sendable {
    func update(_ meetings: [Meeting]) async throws
    func search(_ request: ChatRequest, reusingPreviousSources: Bool) async throws -> ChatSearchResult
    func search(_ request: ChatRequest, reusingPreviousSources: Bool,
                beforeEmbedding: @escaping @Sendable () async throws -> Void) async throws -> ChatSearchResult
    func prepare(_ meetings: [Meeting]) async throws
    func release() async
}

extension MeetingChatRetrieving {
    nonisolated func prepare(_ meetings: [Meeting]) async throws {}
    nonisolated func search(_ request: ChatRequest, reusingPreviousSources: Bool,
                           beforeEmbedding: @escaping @Sendable () async throws -> Void) async throws -> ChatSearchResult {
        // Unknown retrievers retain the conservative resource handoff. The live index
        // requests it only if this particular search actually needs an embedding model.
        try await beforeEmbedding()
        return try await search(request, reusingPreviousSources: reusingPreviousSources)
    }
}

nonisolated protocol MeetingChatGenerating: Sendable {
    func routeChat(_ request: ChatRequest, directory: URL) async throws -> ChatRoute
    func answerChat(_ request: ChatRequest, route: ChatRoute, search: ChatSearchResult, directory: URL,
                    emit: @escaping @Sendable (ChatEvent) async throws -> Void) async throws
    func release() async
    func releaseAfterIdle() async
}

nonisolated struct LocalMeetingChatService: MeetingChatService {
    let index: any MeetingChatRetrieving
    let model: any MeetingChatGenerating
    func release() async { await index.release(); await model.release() }
    func updateLibrary(_ meetings: [Meeting]) async throws { try await index.update(meetings) }
    func prepareLibrary(_ meetings: [Meeting]) async throws {
        // Called under the coordinator's idle-work lease, never alongside inference.
        await model.release()
        do {
            try Task.checkCancellation()
            try await index.prepare(meetings)
            await index.release()
        } catch {
            await index.release()
            throw error
        }
    }
    func respond(_ request: ChatRequest, emit: @escaping @Sendable (ChatEvent) async throws -> Void) async throws {
        guard let directory = request.modelDirectory else { throw AIError.message("Finish AI setup to continue.") }
        do {
            try Task.checkCancellation()
            await index.release()
            try await emit(.stage("Preparing answer"))
            let social = ChatResponsePolicy.isSocialMessage(request.question)
            let route: ChatRoute
            if let fastRoute = ChatResponsePolicy.fastRoute(request) { route = fastRoute }
            else {
                let classified = try await model.routeChat(request, directory: directory)
                // A new factual question can be conversationally a "follow-up" but
                // still need different passages. Only an explicit transformation
                // recognized above may restrict retrieval to the earlier evidence.
                route = classified == .followUp ? .meetings : classified
            }
            try Task.checkCancellation()
            let result: ChatSearchResult
            if route == .general {
                result = .init(sources: [])
            } else {
                try Task.checkCancellation()
                try await emit(.stage("Finding relevant notes"))
                result = try await index.search(request, reusingPreviousSources: route == .followUp) {
                    // Counts, existing-source follow-ups and summary lookups need no
                    // MiniLM. Keep Qwen ready unless the index actually needs its memory.
                    try Task.checkCancellation()
                    await model.release()
                    try Task.checkCancellation()
                }
                await index.release()
                try Task.checkCancellation()
                if let answer = result.directAnswer {
                    try await emit(.complete(answer, result.sources, result.notice))
                    await model.releaseAfterIdle()
                    return
                }
                try await emit(.stage("Loading AI"))
            }
            var answerRequest = request
            // A standalone greeting or thanks must not restart an earlier recording's topic.
            if social { answerRequest.history = [] }
            try await model.answerChat(answerRequest, route: route, search: result, directory: directory, emit: emit)
            try Task.checkCancellation()
            await model.releaseAfterIdle()
        } catch {
            await release()
            throw error
        }
    }
}
