import Foundation
import Accelerate
import MLX

nonisolated protocol MeetingEmbedding: Sendable {
    var identity: String { get }
    func encode(_ text: String) async throws -> [[Float]]
    func release() async
}
nonisolated enum AIError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { text } else { nil } }
}

@main struct EmbeddingProbe {
    static func main() async throws {
        let directory = URL(filePath: CommandLine.arguments[1])
        let model = BundledMeetingEmbedder(directory: directory)
        let documents = [
            "Cobalt launch tasks: Maya must email the revised proposal before Friday.",
            "Orchid testing found excessive battery consumption during camera capture.",
            "The customer prefers a quieter rollout with fewer participants.",
            "Northstar's budget was approved at forty thousand dollars.",
            "Northstar's budget was rejected at the subsequent review."]
        let questions: [(String, Int?)] = [
            ("Cobalt proposal Friday", 0), ("Orchid battery camera", 1),
            ("Who needs to send the updated offer ahead of the deadline?", 0),
            ("Why does taking photographs drain the phone so quickly?", 1),
            ("Does the client want a smaller release?", 2),
            ("Was Northstar funding accepted or refused?", 4),
            ("What is the submarine's maximum operating depth?", nil)]
        let start = Date()
        var vectors: [[Float]] = []
        for text in documents { vectors.append(try await model.encode(text)[0]) }
        for (question, expected) in questions {
            let query = try await model.encode(question)[0]
            let scores = vectors.enumerated().map { ($0.offset, vDSP.dot(query, $0.element)) }.sorted { $0.1 > $1.1 }
            guard let best = scores.first else { fatalError("Empty results") }
            print("\(question): passage=\(best.0), cosine=\(best.1)")
            if let expected { precondition(best.0 == expected && best.1 >= 0.35) }
            else { precondition(best.1 < 0.35) }
        }
        let chunks = try await model.encode(String(repeating: "A technical conversation about camera battery usage and performance. ", count: 80))
        precondition(chunks.count > 1 && chunks.allSatisfy { $0.count == 384 })
        print("Elapsed=\(Date().timeIntervalSince(start))s; chunks=\(chunks.count); MLX peak=\(Memory.peakMemory) bytes")
        await model.release()
        let loaded = await model.isLoaded
        precondition(!loaded)
        print("Released: MLX active=\(Memory.activeMemory), cache=\(Memory.cacheMemory)")
    }
}
