import Foundation
import MLXLMCommon

nonisolated enum ChatAnswerRepair {
    /// A repair must see the rejected answer and the actual validation failure. Asking
    /// for another fresh answer at temperature zero can repeat the identical mistake.
    static func messages(prompt: String, instructions: String, rejectedAnswer: String,
                         question: String,
                         reason: String, route: ChatRoute, sourceCount: Int,
                         tokenizer: any MLXLMCommon.Tokenizer, inputBudget: Int = 4096) throws -> [Chat.Message] {
        let correction: String
        if route == .general {
            correction = """
            Correct your previous answer. Validation failed: \(reason)
            Give a complete, nonempty answer to the user's question. No meeting sources were supplied:
            remove [sN] labels and unsupported claims about the user's personal information.
            Return only the corrected answer, without discussing this correction.
            """
        } else {
            let labels = (0..<sourceCount).map { "[s\($0 + 1)]" }.joined(separator: ", ")
            correction = """
            Correct your previous answer. Validation failed: \(reason)
            Your previous answer is a draft, not evidence. Check it against CURRENT SOURCES above.
            Answer the specific USER QUESTION, not a different or more general question.
            If a requested detail is absent, return exactly NO_EVIDENCE. Do not substitute a general overview.
            For each supported meeting fact, copy the matching source label immediately after the fact.
            Allowed labels: \(labels).
            For example, a fact supported by source s1 ends with [s1]. Use only labels whose text supports the fact.
            Remove unsupported details. If CURRENT SOURCES cannot answer the question, return exactly NO_EVIDENCE.
            Otherwise return the corrected answer WITH inline source labels. No preamble or explanation of this correction.
            USER QUESTION: \(question)
            """
        }
        var draftTokens = Array(tokenizer.encode(text: rejectedAnswer, addSpecialTokens: false).prefix(512))
        while true {
            let messages: [Chat.Message] = [
                .user(prompt),
                .assistant(tokenizer.decode(tokenIds: draftTokens, skipSpecialTokens: true)),
                .user(correction)
            ]
            let dictionaries: [[String: any Sendable]] = ([Chat.Message.system(instructions)] + messages).map {
                ["role": $0.role.rawValue, "content": $0.content]
            }
            let count = try tokenizer.applyChatTemplate(messages: dictionaries, tools: nil,
                additionalContext: ["enable_thinking": false]).count
            if count <= inputBudget { return messages }
            guard !draftTokens.isEmpty else {
                throw AIError.message("There is too much context to check this answer. Ask a narrower question.")
            }
            draftTokens.removeLast(min(draftTokens.count, max(32, count - inputBudget)))
        }
    }
}
