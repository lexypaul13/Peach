import Foundation
import Testing
@testable import Peach

private actor PreparationProbe {
    private var events: Set<String> = []
    private var waiters: [String: [CheckedContinuation<Void, Never>]] = [:]
    private var gate: CheckedContinuation<Void, Never>?
    private var opened = false
    var calls = 0

    func record(_ event: String) {
        events.insert(event)
        for waiter in waiters.removeValue(forKey: event) ?? [] { waiter.resume() }
    }
    func wait(_ event: String) async {
        if events.contains(event) { return }
        await withCheckedContinuation { waiters[event, default: []].append($0) }
    }
    func open() { opened = true; gate?.resume(); gate = nil }
    func prepare(_ meetings: [Meeting], fail: Bool = false) async throws {
        calls += 1
        record("started")
        if fail { throw AIError.message("Test indexing failure") }
        await withTaskCancellationHandler {
            if !opened { await withCheckedContinuation { gate = $0 } }
        } onCancel: {
            Task { await self.record("cancelled") }
        }
        record("released")
        try Task.checkCancellation()
    }
}

@MainActor struct ChatPreparationSchedulingTests {
    private func setup(_ probe: PreparationProbe, fail: Bool = false) throws -> (URL, InMemoryMeetingLibraryRepository, MeetingAICoordinator) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let files = try LocalFileStore(root: root)
        let repository = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot())
        let installer = try AIModelInstaller(root: root, manifests: [], ready: ["qwen"])
        let queue = MeetingAICoordinator(installer: installer, repository: repository, files: files, changed: {})
        queue.prepareSearch = { meetings in try await probe.prepare(meetings, fail: fail) }
        return (root, repository, queue)
    }

    @Test(.timeLimit(.minutes(1)))
    func chatWaitsForCancelledPreparationToReleaseResources() async throws {
        let probe = PreparationProbe()
        let (root, _, queue) = try setup(probe)
        defer { try? FileManager.default.removeItem(at: root) }
        queue.reconcile()
        await probe.wait("started")
        let id = UUID()
        let acquisition = Task { try await queue.acquireChat(id) }
        await probe.wait("cancelled")
        #expect(queue.chatID == id)
        #expect(queue.isPreparingSearch)
        await probe.open()
        try await acquisition.value
        #expect(!queue.isPreparingSearch)
        queue.recording = true
        queue.finishChat(id)
        #expect(await probe.calls == 1)
    }

    @Test(.timeLimit(.minutes(1)), arguments: ["recording", "background", "memory"])
    func preparationStopsForHigherPriorityEvents(_ event: String) async throws {
        let probe = PreparationProbe()
        let (root, _, queue) = try setup(probe)
        defer { try? FileManager.default.removeItem(at: root) }
        queue.reconcile()
        await probe.wait("started")
        switch event {
        case "recording": queue.recording = true
        case "background": queue.foreground = false
        default: queue.pauseForMemoryPressure()
        }
        await probe.wait("cancelled")
        await probe.open()
        await queue.waitForSearchPreparation()
        #expect(!queue.isPreparingSearch)
        queue.reconcile()
        #expect(await probe.calls == 1)
        if event == "recording" { queue.recording = false }
        else { queue.foreground = true }
        await queue.waitForSearchPreparation()
        #expect(await probe.calls == 2)
    }

    @Test(.timeLimit(.minutes(1)))
    func foregroundAndChatWaitForOutstandingIdleCleanup() async throws {
        let cleanup = PreparationProbe()
        let preparation = PreparationProbe()
        await preparation.open()
        let (root, _, queue) = try setup(preparation)
        defer { try? FileManager.default.removeItem(at: root) }
        queue.foreground = false
        queue.releaseIdleChatResources { try? await cleanup.prepare([]) }
        await cleanup.wait("started")
        queue.foreground = true
        #expect(!queue.isPreparingSearch)
        #expect(await preparation.calls == 0)
        let id = UUID()
        let finishCleanup = Task { @MainActor in
            #expect(queue.chatID == id)
            await cleanup.open()
        }
        try await queue.acquireChat(id)
        await finishCleanup.value
        #expect(!queue.isPreparingSearch)
        #expect(await preparation.calls == 0)
        queue.recording = true
        queue.finishChat(id)
    }

    @Test(.timeLimit(.minutes(1)))
    func unchangedLibrarySkipsPreparationButEditsAndRestoreInvalidateIt() async throws {
        let probe = PreparationProbe()
        await probe.open()
        let (root, repository, queue) = try setup(probe)
        defer { try? FileManager.default.removeItem(at: root) }
        queue.reconcile()
        await queue.waitForSearchPreparation()
        queue.reconcile()
        await queue.waitForSearchPreparation()
        #expect(await probe.calls == 1)
        #expect(repository.renameMeeting(id: repository.snapshot.meetings[0].id, title: "Changed source"))
        queue.reconcile()
        await queue.waitForSearchPreparation()
        #expect(await probe.calls == 2)
        queue.reset()
        queue.reconcile()
        await queue.waitForSearchPreparation()
        #expect(await probe.calls == 3)
    }

    @Test(.timeLimit(.minutes(1)))
    func failedPreparationDoesNotLoopAndCanRetryAfterReturning() async throws {
        let probe = PreparationProbe()
        let (root, _, queue) = try setup(probe, fail: true)
        defer { try? FileManager.default.removeItem(at: root) }
        queue.reconcile()
        await queue.waitForSearchPreparation()
        queue.reconcile()
        await queue.waitForSearchPreparation()
        #expect(await probe.calls == 1)
        queue.foreground = false
        queue.foreground = true
        await queue.waitForSearchPreparation()
        #expect(await probe.calls == 2)
        #expect(queue.error == nil)
    }
}
