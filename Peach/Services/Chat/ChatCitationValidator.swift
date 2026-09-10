import Foundation

/// The citation number belongs to the saved answer's original source array.
/// Filtering visible buttons must never renumber references in the answer text.
nonisolated struct ChatCitedSource: Identifiable, Equatable, Sendable {
    let number: Int
    let source: ChatSource
    var id: Int { number }
}

nonisolated enum ChatCitationValidator {
    static func validate(_ text: String, sources: [ChatSource], requiresSources: Bool = true) throws -> [ChatSource] {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AIError.message("The answer was empty.")
        }
        let numbers = referencedNumbers(in: text)
        for number in numbers {
            guard let number, number > 0, number <= sources.count else {
                throw AIError.message("An answer referenced a source that was not supplied.")
            }
        }
        guard !requiresSources || !numbers.isEmpty else {
            throw AIError.message("The answer did not cite its sources.")
        }
        // Saved answers retain the full array so existing [sN] references remain valid.
        // Presentation and follow-up retrieval use citedSources to select actual evidence.
        return sources
    }

    /// Works for both newly generated answers and older chats saved with unused sources.
    /// Invalid references never become actionable buttons; valid references appear once.
    static func citedSources(in text: String, sources: [ChatSource]) -> [ChatCitedSource] {
        let numbers = Set(referencedNumbers(in: text).compactMap { $0 })
        return sources.enumerated().compactMap { index, source in
            let number = index + 1
            return numbers.contains(number) ? ChatCitedSource(number: number, source: source) : nil
        }
    }

    /// Source numbers are local to each answer. Rebuild history labels against the
    /// current evidence without changing the saved answer or trusting stale content.
    static func contextText(_ message: ChatMessage, currentSources: [ChatSource]) -> String {
        message.text.replacing(/\[s(\d+)\]/) { match in
            guard let number = Int(match.output.1), number > 0, number <= message.sources.count else { return "" }
            let original = message.sources[number - 1]
            guard let index = currentSources.firstIndex(where: {
                $0.id == original.id && $0.meetingID == original.meetingID && $0.revision == original.revision
            }) else { return "" }
            return "[s\(index + 1)]"
        }
    }

    private static func referencedNumbers(in text: String) -> [Int?] {
        text.matches(of: /\[s(\d+)\]/).map { Int($0.output.1) }
    }
}
