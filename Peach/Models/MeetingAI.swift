import Foundation

nonisolated struct MeetingDecision: Codable, Equatable, Sendable, Identifiable {
    var id = UUID()
    var text: String
    var sourceIDs: [UUID] = []
}
nonisolated struct AIGeneratedResult: Codable, Equatable, Sendable {
    var summary: String
    var decisions: [MeetingDecision]
    var actions: [MeetingActionItem]
    var suggestedTitle: String? = nil

    static func normalizedTitle(_ value: String?) -> String? {
        guard let value else { return nil }
        let title = value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return !title.isEmpty && title.count <= 80 ? title : nil
    }
}
nonisolated enum AIJobState: String, Codable, Sendable {
    case waiting, transcribing, diarizing, generating, paused, failed, cancelled, complete
    var label: String {
        switch self {
        case .waiting: "Waiting for AI setup"
        case .transcribing: "Transcribing locally"
        case .diarizing: "Identifying speakers"
        case .generating: "Preparing your meeting"
        case .paused: "Processing paused"
        case .failed: "Processing needs attention"
        case .cancelled: "Processing cancelled"
        case .complete: "Meeting ready"
        }
    }
}
nonisolated struct MeetingAI: Codable, Equatable, Sendable {
    var state: AIJobState = .waiting
    var generation = UUID()
    var error: String?
    var completedAudioSegments = 0
    var rawTranscript: [TranscriptSegment] = []
    var alignedTranscript: [TranscriptSegment]?
    var chunks: [AIGeneratedResult] = []
    var decisions: [MeetingDecision] = []
    var pendingResult: AIGeneratedResult?
    var editedSections: Set<String> = []
    var modelRevision: String?
    var progress: Double = 0
}
nonisolated struct SpeakerInterval: Sendable {
    var speaker: String
    var start: Double
    var end: Double
}
nonisolated enum AIError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { text } else { nil } }
}
nonisolated enum TranscriptAlignment {
    static func passages(_ words: [TranscriptSegment]) -> [TranscriptSegment] {
        var result: [TranscriptSegment] = []
        for word in words {
            if let last = result.last, last.speaker == word.speaker,
               let start = last.startSeconds, let end = word.endSeconds, end - start <= 30,
               last.text.count + word.text.count < 600 {
                result[result.count - 1].text += " " + word.text.trimmingCharacters(in: .whitespacesAndNewlines)
                result[result.count - 1].endSeconds = word.endSeconds
            } else { result.append(word) }
        }
        return result
    }
    static func align(_ words: [TranscriptSegment], speakers: [SpeakerInterval]) -> [TranscriptSegment] {
        words.map { word in
            var word = word
            guard let start = word.startSeconds, let end = word.endSeconds, end > start else { return word }
            let matches = speakers.map { ($0.speaker, max(0, min(end, $0.end) - max(start, $0.start))) }
                .filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
            if let best = matches.first, best.1 / (end - start) >= 0.5,
               !matches.dropFirst().contains(where: { $0.0 != best.0 && $0.1 > best.1 * 0.5 }) {
                word.speaker = best.0
            } else { word.speaker = "Unknown speaker" }
            return word
        }
    }
}
