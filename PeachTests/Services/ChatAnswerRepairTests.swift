import Foundation
import MLXLMCommon
import Testing
@testable import Peach

nonisolated private struct RepairTestTokenizer: MLXLMCommon.Tokenizer {
    func encode(text: String, addSpecialTokens: Bool) -> [Int] { text.utf8.map(Int.init) }
    func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String { String(decoding: tokenIds.map(UInt8.init), as: UTF8.self) }
    func convertTokenToId(_ token: String) -> Int? { nil }
    func convertIdToToken(_ id: Int) -> String? { nil }
    var bosToken: String? { nil }
    var eosToken: String? { nil }
    var unknownToken: String? { nil }
    func applyChatTemplate(messages: [[String: any Sendable]], tools: [[String: any Sendable]]?,
                           additionalContext: [String: any Sendable]?) throws -> [Int] {
        Array(repeating: 1, count: messages.reduce(0) { $0 + (($1["content"] as? String)?.utf8.count ?? 0) + 8 })
    }
}

struct ChatAnswerRepairTests {
    private let tokenizer = RepairTestTokenizer()
    private let prompt = "CURRENT SOURCES:\n[s1] The event was in March.\n[s2] Tokyo was affected.\nUSER QUESTION:\nWhat happened?"
    private let reason = "The answer did not cite its sources."

    @Test func correctsTheActualDraftUsingStructuredRolesAndSpecificFailure() throws {
        let draft = "The event was in March in Tokyo."
        let messages = try ChatAnswerRepair.messages(prompt: prompt, instructions: "Use sources.",
            rejectedAnswer: draft, question: "What happened?", reason: reason, route: .meetings, sourceCount: 2, tokenizer: tokenizer)
        #expect(messages.map(\.role) == [.user, .assistant, .user])
        #expect(messages[0].content == prompt)
        #expect(messages[1].content == draft)
        #expect(messages[2].content.contains(reason))
        #expect(messages[2].content.contains("Allowed labels: [s1], [s2]."))
        #expect(messages[2].content.contains("not evidence"))
        #expect(messages[2].content.contains("Remove unsupported details"))
        #expect(messages[2].content.contains("NO_EVIDENCE"))
        #expect(!messages[2].content.contains("[s3]"))
    }

    @Test func generalConversationRepairDoesNotDemandMeetingCitations() throws {
        let messages = try ChatAnswerRepair.messages(prompt: "Hello", instructions: "Be helpful.",
            rejectedAnswer: "Hello [s1]", question: "Hello", reason: "A source was not supplied.", route: .general,
            sourceCount: 0, tokenizer: tokenizer)
        #expect(messages[2].content.contains("No meeting sources were supplied"))
        #expect(!messages[2].content.contains("Allowed labels"))
    }

    @Test func tokenBudgetTrimsDraftWithoutChangingSourcesOrCorrection() throws {
        let empty = try ChatAnswerRepair.messages(prompt: prompt, instructions: "Use sources.",
            rejectedAnswer: "", question: "What happened?", reason: reason, route: .meetings, sourceCount: 2, tokenizer: tokenizer)
        let base = 8 + "Use sources.".utf8.count + empty.reduce(0) { $0 + $1.content.utf8.count + 8 }
        let budget = base + 64
        let messages = try ChatAnswerRepair.messages(prompt: prompt, instructions: "Use sources.",
            rejectedAnswer: String(repeating: "draft ", count: 1000), question: "What happened?", reason: reason, route: .meetings,
            sourceCount: 2, tokenizer: tokenizer, inputBudget: budget)
        #expect(messages[0].content == prompt)
        #expect(messages[1].content.utf8.count <= 64)
        #expect(messages[2].content == empty[2].content)
    }

    @Test func excessiveSourceContextFailsInsteadOfDroppingEvidence() {
        #expect(throws: (any Error).self) {
            try ChatAnswerRepair.messages(prompt: String(repeating: "source", count: 1000),
                instructions: "Use sources.", rejectedAnswer: "Draft", question: "What happened?", reason: reason,
                route: .meetings, sourceCount: 2, tokenizer: tokenizer, inputBudget: 100)
        }
    }
}
