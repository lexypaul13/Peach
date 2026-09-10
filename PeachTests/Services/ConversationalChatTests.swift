import Foundation
import Testing
@testable import Peach

private actor ChatRouteTrace {
    var calls: [String] = []
    var answeredRequest: ChatRequest?
    var answeredSources: [ChatSource] = []
    var completedText: String?
    func record(_ call: String) { calls.append(call) }
    func answer(_ request: ChatRequest, sources: [ChatSource]) {
        answeredRequest = request; answeredSources = sources
    }
    func receive(_ event: ChatEvent) {
        if case .complete(let text, _, _) = event { completedText = text }
    }
}

nonisolated private struct RoutingTestModel: MeetingChatGenerating {
    let trace: ChatRouteTrace
    var route: ChatRoute = .general
    var delayRouting = false
    var failRouting = false
    var failAnswer = false
    func routeChat(_ request: ChatRequest, directory: URL) async throws -> ChatRoute {
        await trace.record("route")
        if delayRouting { try await Task.sleep(for: .seconds(10)) }
        if failRouting { return try ChatRoute.decode("I cannot choose a route") }
        return route
    }
    func answerChat(_ request: ChatRequest, route: ChatRoute, search: ChatSearchResult, directory: URL,
                    emit: @escaping @Sendable (ChatEvent) async throws -> Void) async throws {
        await trace.record("answer")
        await trace.answer(request, sources: search.sources)
        if failAnswer { throw AIError.message("Generation failed") }
        try await emit(.stage("Writing answer"))
        try await emit(.text("Model response"))
        try await emit(.complete("Model response", search.sources, nil))
    }
    func release() async { await trace.record("release model") }
    func releaseAfterIdle() async { await trace.record("idle model") }
}

nonisolated private struct RoutingTestIndex: MeetingChatRetrieving {
    let trace: ChatRouteTrace
    var result = ChatSearchResult(sources: [])
    func update(_ meetings: [Meeting]) async throws {}
    func search(_ request: ChatRequest, reusingPreviousSources: Bool) async throws -> ChatSearchResult {
        await trace.record(reusingPreviousSources ? "reuse sources" : "search")
        return result
    }
    func release() async { await trace.record("release index") }
}

struct ConversationalChatTests {
    private func request(_ question: String = "Help me plan a presentation") -> ChatRequest {
        .init(question: question, history: [], scope: .allMeetings,
              meetings: TestFixtures.snapshot().meetings, modelDirectory: URL(filePath: "/unused-test-model"))
    }

    @Test(arguments: ["Hi!", "What can you do?", "How can you help me?", "Who are you?"])
    func clearGeneralMessagesHaveAFastRouteInEitherScope(_ question: String) {
        var input = request(question)
        #expect(ChatResponsePolicy.fastRoute(input) == .general)
        input.scope = .meeting(input.meetings[0].id)
        #expect(ChatResponsePolicy.fastRoute(input) == .general)
    }

    @Test(arguments: ["Summarize my meeting", "Please show my personal notes", "What did we discuss in this recording?",
                      "What does the transcript say about the deadline?", "How many tasks are in our saved meetings?",
                      "What happened in 2006 in the Buddhafield recording? Please cite the transcript."])
    func explicitSavedContentHasAFastEvidenceRoute(_ question: String) {
        #expect(ChatResponsePolicy.fastRoute(request(question)) == .meetings)
    }

    @Test(arguments: ["Hi, what did we decide in my recording?", "What did we decide?", "How do I run a good meeting?",
                      "What is a transcript?", "What should I write in my notes?", "Show me how to organize my notes",
                      "Give me a summary of tips for my meetings", "Find useful techniques for my meetings",
                      "List best practices for my meetings", "Summarize the notes below",
                      "Summarize my meeting and explain photosynthesis", "What did we discuss in my meeting? What's 2+2?",
                      "Explain the phrase ‘my notes’", "What does \"my transcript\" mean?",
                      "Translate 'summarize my meetings' into French", "Make that shorter and find the budget"])
    func ambiguousQuotedAndMixedRequestsKeepContextualRouting(_ question: String) {
        var input = request(question)
        input.scope = .meeting(input.meetings[0].id)
        #expect(ChatResponsePolicy.fastRoute(input) == nil)
    }

    @Test(arguments: ["Make it shorter", "Please explain that", "Could you rephrase your last answer?",
                      "Turn your response into bullet points", "Translate that into French"])
    func transformationsUseTheImmediatelyPreviousCompletedAnswer(_ question: String) throws {
        var input = request(question)
        input.scope = .meeting(input.meetings[0].id)
        #expect(ChatResponsePolicy.fastRoute(input) == nil)
        input.history = [.init(isUser: false, text: "General advice")]
        #expect(ChatResponsePolicy.fastRoute(input) == .general)
        let source = try #require(MeetingChatIndex.sources(for: input.meetings).first)
        input.history.append(.init(isUser: false, text: "A saved fact. [s1]", sources: [source]))
        #expect(ChatResponsePolicy.fastRoute(input) == .followUp)
        input.history.append(.init(isUser: false, text: "Unfinished", status: .failed))
        #expect(ChatResponsePolicy.fastRoute(input) == nil)
        input.history.append(.init(isUser: true, text: "A new topic"))
        #expect(ChatResponsePolicy.fastRoute(input) == nil)
    }

    @Test func aSourceArrayWithoutAnActualCitationCannotTriggerFastSourceReuse() throws {
        var input = request("Make that shorter")
        let source = try #require(MeetingChatIndex.sources(for: input.meetings).first)
        input.history = [.init(isUser: false, text: "An uncited answer", sources: [source])]
        #expect(ChatResponsePolicy.fastRoute(input) == nil)
    }

    @Test func sourceBackedTransformationsSkipClassificationButStillRehydrateEvidence() async throws {
        let trace = ChatRouteTrace()
        var input = request("Make that shorter")
        let source = try #require(MeetingChatIndex.sources(for: input.meetings).first)
        input.history = [.init(isUser: false, text: "A saved fact. [s1]", sources: [source])]
        let service = LocalMeetingChatService(index: RoutingTestIndex(trace: trace, result: .init(sources: [source])),
            model: RoutingTestModel(trace: trace, failRouting: true))
        try await service.respond(input) { _ in }
        #expect(await trace.calls == ["release index", "release model", "reuse sources", "release index", "answer", "idle model"])
        #expect(await trace.answeredSources == [source])
    }

    @Test(arguments: ["Hi", "HELLO, Peach!", "Thank you", "Good morning"])
    func socialMessagesCannotRetrieveOrRepeatAnEarlierMeeting(_ question: String) async throws {
        let trace = ChatRouteTrace()
        let sources = MeetingChatIndex.sources(for: TestFixtures.snapshot().meetings)
        let service = LocalMeetingChatService(index: RoutingTestIndex(trace: trace, result: .init(sources: sources)),
            model: RoutingTestModel(trace: trace, route: .meetings))
        var input = request(question)
        input.history = [.init(isUser: true, text: "What happened in 2006?"),
                         .init(isUser: false, text: "Members left the group. [s1]", sources: sources)]
        try await service.respond(input) { _ in }
        #expect(await trace.calls == ["release index", "answer", "idle model"])
        #expect(await trace.answeredSources.isEmpty)
        #expect(await trace.answeredRequest?.history.isEmpty == true)
    }

    @Test func greetingWithAMeetingQuestionStillUsesEvidence() async throws {
        let trace = ChatRouteTrace()
        let sources = Array(MeetingChatIndex.sources(for: TestFixtures.snapshot().meetings).prefix(1))
        let service = LocalMeetingChatService(index: RoutingTestIndex(trace: trace, result: .init(sources: sources)),
            model: RoutingTestModel(trace: trace, route: .meetings))
        try await service.respond(request("Hi, what did we decide in my recording?")) { _ in }
        #expect(await trace.calls.contains("search"))
        #expect(await trace.answeredSources == sources)
    }

    @Test func ambiguousRoutingFailsWithoutSearchingOrInventingAnAnswer() async throws {
        let trace = ChatRouteTrace()
        let service = LocalMeetingChatService(index: RoutingTestIndex(trace: trace), model: RoutingTestModel(trace: trace, failRouting: true))
        await #expect(throws: (any Error).self) { try await service.respond(request()) { _ in } }
        #expect(await trace.calls == ["release index", "route", "release index", "release model"])
    }

    @Test func harmlessRouterFormattingIsAccepted() throws {
        #expect(try ChatRoute.decode(" **general**\n") == .general)
        #expect(try ChatRoute.decode("\"MEETINGS\"") == .meetings)
        #expect(try ChatRoute.decode("`FOLLOW_UP`.") == .followUp)
        #expect(throws: (any Error).self) { try ChatRoute.decode("GENERAL or MEETINGS") }
    }

    @Test func missingEvidenceCompletesWithoutInventedSourcesButUnsupportedClaimsStillFail() throws {
        let source = MeetingChatIndex.sources(for: TestFixtures.snapshot().meetings)[0]
        let result = try ChatResponsePolicy.validatedAnswer("NO_EVIDENCE", route: .meetings, sources: [source])
        #expect(result.text.contains("selected passages"))
        #expect(result.sources.isEmpty)
        for wording in ["The exact subject line of the mass email in 2006 is not provided in the supplied sources.",
                        "The budget is not specified in the transcript.", "I couldn't find that detail in the selected passages.",
                        "No evidence is available regarding the arrest of the individuals involved in the Japanese train massacre.",
                        "No evidence exists regarding the arrest of the individuals involved in the Tokyo subway sarin gas attack in 1995.",
                        "No information was found about the membership count.",
                        "No evidence provided.",
                        "I couldn’t find that detail in the selected passages.", "I can’t find the date in the supplied sources."] {
            let abstention = try ChatResponsePolicy.validatedAnswer(wording, route: .meetings, sources: [source])
            #expect(abstention.text == ChatResponsePolicy.noEvidenceAnswer)
            #expect(abstention.sources.isEmpty)
        }
        #expect(try ChatResponsePolicy.validatedAnswer("NO_EVIDENCE", route: .followUp, sources: []).sources.isEmpty)
        for text in ["The exact subject line is not specified in the transcript. [s1]",
                     "The exact subject line is not provided in the transcript [s1]."] {
            let citedAbstention = try ChatResponsePolicy.validatedAnswer(text, route: .meetings, sources: [source])
            #expect(citedAbstention.text == ChatResponsePolicy.noEvidenceAnswer)
            #expect(citedAbstention.sources.isEmpty)
        }
        for text in ["The budget was approved.", "NO_EVIDENCE but the budget was approved.", "I could not find it. [s99]", "",
                     "The budget is not specified in the transcript. It was $50,000.",
                     "The budget is not specified in the transcript. [s99]",
                     "The budget is not specified in the transcript [s99].",
                     "No evidence is available regarding arrests. However, all members were arrested.",
                     "No evidence is available regarding arrests [s99].",
                     "The budget was not approved."] {
            #expect(throws: (any Error).self) { try ChatResponsePolicy.validatedAnswer(text, route: .meetings, sources: [source]) }
        }
        #expect(try ChatResponsePolicy.validatedAnswer("The budget was approved. [s1]", route: .meetings, sources: [source]).sources == [source])
        #expect(try ChatResponsePolicy.validatedAnswer("Hello!", route: .general, sources: []).text == "Hello!")
        #expect(ChatResponsePolicy.visibleAnswer("NO_EVID", route: .meetings).isEmpty)
    }

    @Test(arguments: ["Hi!", "What's 2 + 2?", "What can you do?", "Help me plan a presentation"])
    func generalQuestionsUseModelWithoutRetrieval(_ question: String) async throws {
        let trace = ChatRouteTrace()
        let service = LocalMeetingChatService(index: RoutingTestIndex(trace: trace), model: RoutingTestModel(trace: trace))
        try await service.respond(request(question)) { await trace.receive($0) }
        #expect(await trace.calls == (ChatResponsePolicy.fastRoute(request(question)) != nil ? ["release index", "answer", "idle model"] : ["release index", "route", "answer", "idle model"]))
        #expect(await trace.answeredRequest?.question == question)
        #expect(await trace.answeredSources.isEmpty)
        #expect(await trace.completedText == "Model response")
    }

    @Test func generalFollowUpsKeepContextEvenInMeetingScope() async throws {
        let trace = ChatRouteTrace()
        let service = LocalMeetingChatService(index: RoutingTestIndex(trace: trace), model: RoutingTestModel(trace: trace))
        var input = request("Make it shorter")
        input.scope = .meeting(input.meetings[0].id)
        input.history = [.init(isUser: true, text: "Draft a meeting invitation"), .init(isUser: false, text: "An invitation")]
        try await service.respond(input) { _ in }
        #expect(await trace.calls.contains("route") == false)
        #expect(await trace.answeredRequest?.history == input.history)
        #expect(await trace.answeredRequest?.scope == input.scope)
        #expect(await trace.answeredSources.isEmpty)
    }

    @Test(arguments: [ChatRoute.meetings, .followUp])
    func meetingQuestionsReleaseModelsBeforeSwitchingStages(_ route: ChatRoute) async throws {
        let trace = ChatRouteTrace()
        let sources = Array(MeetingChatIndex.sources(for: TestFixtures.snapshot().meetings).prefix(1))
        let service = LocalMeetingChatService(index: RoutingTestIndex(trace: trace, result: .init(sources: sources)),
            model: RoutingTestModel(trace: trace, route: route))
        try await service.respond(request("What did we decide?")) { _ in }
        #expect(await trace.calls == ["release index", "route", "release model", "search", "release index", "answer", "idle model"])
        #expect(await trace.answeredSources == sources)
    }

    @Test func structuredAnswersBypassGeneration() async throws {
        let trace = ChatRouteTrace()
        let service = LocalMeetingChatService(index: RoutingTestIndex(trace: trace, result: .init(sources: [], directAnswer: "2 open tasks")),
            model: RoutingTestModel(trace: trace, route: .meetings))
        try await service.respond(request("How many open tasks?")) { await trace.receive($0) }
        #expect(await trace.completedText == "2 open tasks")
        #expect(await trace.calls == ["release index", "route", "release model", "search", "release index", "idle model"])
    }

    @Test func cancellationDuringRoutingReleasesResourcesWithoutAnswering() async throws {
        let trace = ChatRouteTrace()
        let service = LocalMeetingChatService(index: RoutingTestIndex(trace: trace), model: RoutingTestModel(trace: trace, delayRouting: true))
        let input = request()
        let task = Task { try await service.respond(input) { _ in } }
        for _ in 0..<100 {
            if await trace.calls.contains("route") { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await trace.calls.contains("route"))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(await trace.calls == ["release index", "route", "release index", "release model"])
    }

    @Test func generationFailureReleasesResourcesAndMissingModelsDoNotStartWork() async throws {
        let trace = ChatRouteTrace()
        let service = LocalMeetingChatService(index: RoutingTestIndex(trace: trace), model: RoutingTestModel(trace: trace, failAnswer: true))
        await #expect(throws: (any Error).self) { try await service.respond(request()) { _ in } }
        #expect(await trace.calls == ["release index", "route", "answer", "release index", "release model"])
        let calls = await trace.calls
        var missing = request(); missing.modelDirectory = nil
        await #expect(throws: (any Error).self) { try await service.respond(missing) { _ in } }
        #expect(await trace.calls == calls)
    }

    @Test func generalAnswersNeedNoSourcesButCannotInventThem() throws {
        #expect(try ChatCitationValidator.validate("4", sources: [], requiresSources: false).isEmpty)
        #expect(throws: (any Error).self) { try ChatCitationValidator.validate("4 [s1]", sources: [], requiresSources: false) }
        #expect(throws: (any Error).self) { try ChatCitationValidator.validate(" ", sources: [], requiresSources: false) }
        #expect(try ChatRoute.decode(" GENERAL\n") == .general)
        #expect(throws: (any Error).self) { try ChatRoute.decode("I think it is general") }
        #expect(throws: (any Error).self) { try ChatRoute.decode("") }
        #expect(LocalMeetingGenerator.chatVisibleText("<th").isEmpty)
        #expect(LocalMeetingGenerator.chatVisibleText("<think>Reasoning").isEmpty)
        #expect(LocalMeetingGenerator.chatVisibleText("</think> 4") == "4")
    }

    @Test func rewrittenAnswersRehydrateCurrentSourcesAndRespectScopeAndDates() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let index = MeetingChatIndex(url: root.appendingPathComponent("search.sqlite"))
        var first = TestFixtures.meeting(id: UUID(), title: "Cobalt")
        first.personalNotes = "The budget was undecided."
        let other = TestFixtures.meeting(id: UUID(), title: "Other")
        let old = try #require(MeetingChatIndex.sources(for: [first]).first { $0.section == "Personal notes" })
        let unrelated = try #require(MeetingChatIndex.sources(for: [other]).first)
        var input = request("Make that shorter")
        input.scope = .meeting(first.id)
        input.history = [.init(isUser: false, text: "Old answer [s1] [s2]", sources: [old, unrelated])]
        first.personalNotes = "The budget is now approved."
        input.meetings = [first, other]
        let result = try await index.search(input, reusingPreviousSources: true)
        #expect(result.sources.count == 1)
        #expect(result.sources.first?.text == first.personalNotes)
        #expect(result.sources.first?.revision != old.revision)
        #expect(result.notice?.contains("changed") == true)
        input.question = "Make that shorter for 2020-01-01"
        #expect(try await index.search(input, reusingPreviousSources: true).sources.isEmpty)
        input.question = "Make that shorter"; input.meetings = [other]
        let deleted = try await index.search(input, reusingPreviousSources: true)
        #expect(deleted.sources.isEmpty)
        #expect(deleted.directAnswer?.contains("no longer available") == true)
    }

    @Test func failedAndUnboundedHistoryIsNotForwardedToTheModel() {
        var messages = (0..<20).map { ChatMessage(isUser: $0.isMultiple(of: 2), text: String(repeating: "a", count: 3000)) }
        messages.append(.init(isUser: false, text: "Unfinished claim", status: .interrupted))
        let history = ChatResponsePolicy.history(messages)
        #expect(history.count == 6)
        #expect(history.allSatisfy { $0.count < 1300 })
        #expect(!history.contains { $0.contains("Unfinished claim") })
    }

    @Test func newFactualFollowUpsRetrieveBeyondPreviouslyCitedPassages() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let index = MeetingChatIndex(url: root.appendingPathComponent("search.sqlite"))
        var meeting = TestFixtures.meeting(id: UUID(), title: "Tokyo subway history")
        meeting.summary = "The group carried out an attack on the Tokyo subway in 1995."
        meeting.transcript = [.init(speaker: "Speaker 1", timestamp: "01:09",
            text: "By the early 1990s, the group had more than 10,000 members in Japan.")]
        let summary = try #require(MeetingChatIndex.sources(for: [meeting]).first { $0.section == "Summary" })
        let trace = ChatRouteTrace()
        let service = LocalMeetingChatService(index: index, model: RoutingTestModel(trace: trace, route: .followUp))
        var input = request("How many members of the group?")
        input.meetings = [meeting]
        input.history = [.init(isUser: true, text: "Tell me about the Japanese train attack"),
                         .init(isUser: false, text: "A group attacked the Tokyo subway in 1995. [s1]", sources: [summary])]

        try await service.respond(input) { _ in }

        #expect(await trace.answeredSources.contains { $0.timestamp == "01:09" && $0.text.contains("10,000") })
        await service.release()
    }

    @Test func historicalAbstentionRecoveryDoesNotHideGenuineFailures() {
        let text = "No evidence is available regarding the arrest of the individuals involved in the Japanese train massacre."
        let message = ChatMessage(isUser: false, text: text, status: .failed, notice: ChatResponsePolicy.sourceValidationFailure)
        #expect(ChatResponsePolicy.recoveredNoEvidenceAnswer(message) == ChatResponsePolicy.noEvidenceAnswer)
        #expect(message.status == .failed, "Presentation recovery never rewrites stored history.")
        var other = message
        other.notice = "The device ran out of memory."
        #expect(ChatResponsePolicy.recoveredNoEvidenceAnswer(other) == nil)
        other = message; other.status = .interrupted
        #expect(ChatResponsePolicy.recoveredNoEvidenceAnswer(other) == nil)
        other = message; other.text = "The individuals were arrested."
        #expect(ChatResponsePolicy.recoveredNoEvidenceAnswer(other) == nil)
    }
}
