import Foundation
import MLXLMCommon
import Testing
@testable import Peach

nonisolated private struct CacheTestTokenizer: MLXLMCommon.Tokenizer {
    let identity: Int
    func encode(text: String, addSpecialTokens: Bool) -> [Int] { [identity] }
    func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String { String(identity) }
    func convertTokenToId(_ token: String) -> Int? { identity }
    func convertIdToToken(_ id: Int) -> String? { String(identity) }
    var bosToken: String? { nil }
    var eosToken: String? { nil }
    var unknownToken: String? { nil }
    func applyChatTemplate(messages: [[String: any Sendable]], tools: [[String: any Sendable]]?,
                           additionalContext: [String: any Sendable]?) throws -> [Int] { [identity] }
}

private actor TokenizerCacheProbe {
    enum Failure: Error { case unreadable }
    var calls = 0
    let blockFirst: Bool
    let failFirst: Bool
    private var entered = false
    private var enteredWaiter: CheckedContinuation<Void, Never>?
    private var blockedRead: CheckedContinuation<Void, Never>?

    init(blockFirst: Bool = false, failFirst: Bool = false) {
        self.blockFirst = blockFirst
        self.failFirst = failFirst
    }
    func load(_ directory: URL) async throws -> any MLXLMCommon.Tokenizer {
        calls += 1
        let identity = calls
        if identity == 1 && failFirst { throw Failure.unreadable }
        if identity == 1 && blockFirst {
            entered = true
            enteredWaiter?.resume(); enteredWaiter = nil
            await withCheckedContinuation { blockedRead = $0 }
        }
        return CacheTestTokenizer(identity: identity)
    }
    func waitForFirstRead() async {
        if entered { return }
        await withCheckedContinuation { enteredWaiter = $0 }
    }
    func finishFirstRead() {
        blockedRead?.resume(); blockedRead = nil
    }
}

struct LocalTokenizerCacheTests {
    private let first = URL(filePath: "/tmp/peach-tokenizer-tests/qwen-revision-one")
    private let second = URL(filePath: "/tmp/peach-tokenizer-tests/qwen-revision-two")

    @Test func repeatedLocalLoadsReuseTheSameTokenizer() async throws {
        let probe = TokenizerCacheProbe()
        let cache = LocalTokenizerCache { try await probe.load($0) }
        let original = try await cache.load(from: first)
        let repeated = try await cache.load(from: first.appendingPathComponent("."))
        #expect(original.encode(text: "Hello", addSpecialTokens: false) == repeated.encode(text: "Hello", addSpecialTokens: false))
        #expect(await probe.calls == 1)
    }

    @Test func revisionChangesReplaceTheOnlyCachedEntry() async throws {
        let probe = TokenizerCacheProbe()
        let cache = LocalTokenizerCache { try await probe.load($0) }
        let old = try await cache.load(from: first)
        let replacement = try await cache.load(from: second)
        let reopened = try await cache.load(from: first)
        #expect(old.convertTokenToId("hello") == 1)
        #expect(replacement.convertTokenToId("hello") == 2)
        #expect(reopened.convertTokenToId("hello") == 3)
        #expect(await probe.calls == 3)
    }

    @Test func failedLoadsAreRetried() async throws {
        let probe = TokenizerCacheProbe(failFirst: true)
        let cache = LocalTokenizerCache { try await probe.load($0) }
        await #expect(throws: TokenizerCacheProbe.Failure.self) { try await cache.load(from: first) }
        _ = try await cache.load(from: first)
        #expect(await probe.calls == 2)
    }

    @Test(.timeLimit(.minutes(1))) func cancelledReadCannotPopulateTheCache() async throws {
        let probe = TokenizerCacheProbe(blockFirst: true)
        let cache = LocalTokenizerCache { try await probe.load($0) }
        let task = Task { try await cache.load(from: first) }
        await probe.waitForFirstRead()
        task.cancel()
        await probe.finishFirstRead()
        await #expect(throws: CancellationError.self) { try await task.value }
        _ = try await cache.load(from: first)
        #expect(await probe.calls == 2)
    }

    @Test(.timeLimit(.minutes(1))) func olderReadCannotEvictANewerRevision() async throws {
        let probe = TokenizerCacheProbe(blockFirst: true)
        let cache = LocalTokenizerCache { try await probe.load($0) }
        let oldTask = Task { try await cache.load(from: first) }
        await probe.waitForFirstRead()
        let replacement = try await cache.load(from: second)
        await probe.finishFirstRead()
        _ = try await oldTask.value
        let retained = try await cache.load(from: second)
        #expect(replacement.convertTokenToId("hello") == retained.convertTokenToId("hello"))
        #expect(await probe.calls == 2)
    }

    @Test(.timeLimit(.minutes(1))) func clearingDuringAReadPreventsRepopulation() async throws {
        let probe = TokenizerCacheProbe(blockFirst: true)
        let cache = LocalTokenizerCache { try await probe.load($0) }
        let task = Task { try await cache.load(from: first) }
        await probe.waitForFirstRead()
        await cache.removeAll()
        await probe.finishFirstRead()
        _ = try await task.value
        _ = try await cache.load(from: first)
        #expect(await probe.calls == 2)
    }
}
