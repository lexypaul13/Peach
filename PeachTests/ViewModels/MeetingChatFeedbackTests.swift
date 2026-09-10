import Foundation
import Observation
import Testing
@testable import Peach

@MainActor
struct MeetingChatFeedbackTests {
    @Test func failedDeletionKeepsTheConversationAndSelectionUntilRetrySucceeds() {
        let chat = MeetingConversation(scope: .allMeetings, messages: [.init(isUser: true, text: "Saved question")])
        var snapshot = TestFixtures.snapshot()
        snapshot.conversations = [chat]
        var rejectWrites = false
        let repository = InMemoryMeetingLibraryRepository(snapshot: snapshot, saveConversations: { _ in
            if rejectWrites { throw CocoaError(.fileWriteOutOfSpace) }
        })
        let model = MeetingChatViewModel(repository: repository, service: FeedbackChatService())
        model.select(chat)
        rejectWrites = true
        #expect(!model.delete(chat.id))
        #expect(model.history == [chat])
        #expect(model.selectedID == chat.id)
        #expect(model.error != nil)
        rejectWrites = false
        #expect(model.delete(chat.id))
        #expect(model.history.isEmpty)
        #expect(model.selectedID == nil)
        #expect(model.error == nil)
    }

    @Test(.timeLimit(.minutes(1)))
    func failedAnswerOwnsItsFeedbackWithoutASecondErrorBanner() async throws {
        let service = FeedbackChatService(failOnce: true)
        let repository = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot())
        let model = MeetingChatViewModel(repository: repository, service: service)
        model.draft = "What did we discuss?"
        model.send()
        await service.releaseStarted.wait()

        let answer = try #require(model.conversation?.messages.last)
        #expect(answer.status == .failed)
        #expect(answer.notice == FeedbackChatService.failureMessage)
        #expect(answer.text == "A partial answer")
        #expect(model.error == answer.notice)
        #expect(model.standaloneError == nil)
        #expect(!model.isResponding)
        #expect(model.stage == nil)
        #expect(model.isBusy, "Duplicate requests stay blocked until inference resources are released.")
        model.dismissStandaloneError()
        #expect(model.conversation?.messages.last?.notice == answer.notice)

        await service.cleanup.open()
        await waitUntilIdle(model)
    }

    @Test(.timeLimit(.minutes(1)))
    func storageFailureAfterAnAnswerFailureRemainsVisibleAndDismissible() async throws {
        var rejectWrites = false
        let repository = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot(), saveConversations: { _ in
            if rejectWrites { throw CocoaError(.fileWriteOutOfSpace) }
        })
        let service = FeedbackChatService(failOnce: true)
        let model = MeetingChatViewModel(repository: repository, service: service)
        model.draft = "Question"
        model.send()
        await service.releaseStarted.wait()
        await service.cleanup.open()
        await waitUntilIdle(model)
        let failedAnswer = try #require(model.conversation?.messages.last)

        rejectWrites = true
        model.draft = "Another question"
        model.send()

        #expect(!model.isBusy)
        #expect(model.standaloneError == repository.lastError?.localizedDescription)
        #expect(model.standaloneError != nil)
        #expect(model.conversation?.messages.last == failedAnswer)
        #expect(model.draft == "Another question", "The unsent question survives a storage failure.")
        model.dismissStandaloneError()
        #expect(model.standaloneError == nil)
        #expect(model.conversation?.messages.last == failedAnswer)
    }

    @Test(.timeLimit(.minutes(1)))
    func retryClearsPreviousErrorAndReusesTheSameAnswer() async throws {
        let service = FeedbackChatService(failOnce: true)
        let repository = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot())
        let model = MeetingChatViewModel(repository: repository, service: service)
        model.draft = "Question"
        model.send()
        await service.releaseStarted.wait()
        await service.cleanup.open()
        await waitUntilIdle(model)
        let previous = try #require(model.conversation?.messages.last)

        model.retry()
        model.retry()

        #expect(model.error == nil)
        #expect(model.standaloneError == nil)
        #expect(model.isResponding)
        #expect(model.conversation?.messages.last?.id == previous.id)
        #expect(model.conversation?.messages.last?.notice == nil)
        #expect(model.conversation?.messages.last?.text == "")
        #expect(model.conversation?.messages.filter(\.isUser).count == 1)
        await waitUntilIdle(model)
        #expect(model.conversation?.messages.last?.status == .complete)
    }

    @Test(.timeLimit(.minutes(1)))
    func completedAnswerHidesItsSpinnerBeforeResourceCleanupFinishes() async {
        let service = FeedbackChatService()
        let repository = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot())
        let model = MeetingChatViewModel(repository: repository, service: service)
        model.draft = "Question"
        model.send()
        await service.completionDelivered.wait()

        #expect(model.conversation?.messages.last?.status == .complete)
        #expect(model.conversation?.messages.last?.text == "A complete answer")
        #expect(model.stage == nil)
        #expect(!model.isResponding)
        #expect(model.isBusy)
        model.draft = "Too early"
        model.send()
        #expect(model.conversation?.messages.filter(\.isUser).count == 1)

        await service.cleanup.open()
        await waitUntilIdle(model)
        #expect(!model.isBusy)
        #expect(model.draft == "Too early")
    }

    private func waitUntilIdle(_ model: MeetingChatViewModel) async {
        while model.isBusy {
            await withCheckedContinuation { continuation in
                withObservationTracking {
                    _ = model.isBusy
                } onChange: {
                    continuation.resume()
                }
            }
        }
    }
}

private actor FeedbackGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        let pending = waiters
        waiters.removeAll()
        for waiter in pending { waiter.resume() }
    }
}

private actor FeedbackChatService: MeetingChatService {
    static let failureMessage = "Couldn’t verify the answer’s sources. Try a more specific question or retry."
    let cleanup = FeedbackGate()
    let releaseStarted = FeedbackGate()
    let completionDelivered = FeedbackGate()
    private var failOnce: Bool

    init(failOnce: Bool = false) { self.failOnce = failOnce }

    func respond(_ request: ChatRequest, emit: @escaping @Sendable (ChatEvent) async throws -> Void) async throws {
        try await emit(.stage("Writing answer"))
        try await emit(.text("A partial answer"))
        if failOnce {
            failOnce = false
            throw AIError.message(Self.failureMessage)
        }
        try await emit(.complete("A complete answer", [], nil))
        await completionDelivered.open()
        await cleanup.wait()
    }

    func release() async {
        await releaseStarted.open()
        await cleanup.wait()
    }
}
