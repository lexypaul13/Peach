import Accelerate
import Foundation

nonisolated protocol MeetingEmbedding: Sendable {
    var identity: String { get }
    func encode(_ text: String) async throws -> [[Float]]
    func release() async
}

nonisolated struct SemanticHit: Sendable {
    var sourceID: String
    var score: Float
}

/// Stores only derived vectors. Filtering happens on canonical sources BEFORE ranking.
actor MeetingSemanticSearch {
    private struct Entry: Codable {
        var revision: String
        var vectors: [[Float]]
    }
    private struct Cache: Codable {
        var model: String
        var entries: [String: Entry]
    }
    private let file: URL
    private let embedder: any MeetingEmbedding
    // Invalidate vectors previously dominated by the same repeated meeting title.
    private var cacheIdentity: String { embedder.identity + "/passage-body-v2" }
    private var entries: [String: Entry] = [:]
    private var opened = false
    private var dirty = false

    init(file: URL, embedder: any MeetingEmbedding) { self.file = file; self.embedder = embedder }

    /// Called while the resource coordinator holds an idle preparation lease. Completed
    /// passages survive cancellation, so a later pass only embeds the remaining revisions.
    func prepare(candidates: [ChatSource], library: [ChatSource]) async throws {
        try Task.checkCancellation()
        let current = synchronize(library: library)
        var usedModel = false
        var completed = 0
        do {
            for source in candidates where current[source.id] == source.revision {
                try Task.checkCancellation()
                if cachedVectors(for: source) != nil { continue }
                usedModel = true
                let vectors = try await embedder.encode(source.section + ": " + source.text)
                try Task.checkCancellation()
                try validate(vectors)
                entries[source.id] = Entry(revision: source.revision, vectors: vectors)
                dirty = true
                completed += 1
                if completed % 16 == 0 { try persistIfNeeded() }
            }
            try Task.checkCancellation()
            try persistIfNeeded()
            if usedModel { await embedder.release() }
        } catch {
            try? persistIfNeeded()
            if usedModel { await embedder.release() }
            throw error
        }
    }

    func search(question: String, candidates: [ChatSource], library: [ChatSource],
                beforeEmbedding: @escaping @Sendable () async throws -> Void = {}) async throws -> [SemanticHit] {
        try Task.checkCancellation()
        let current = synchronize(library: library)
        let eligible = candidates.filter { current[$0.id] == $0.revision }
        var usedModel = false
        var changed = 0
        do {
            guard !eligible.isEmpty else { try persistIfNeeded(); return [] }
            // Let the caller release Qwen only when this search actually needs MiniLM.
            // Structured answers and existing-source follow-ups never reach this point.
            try await beforeEmbedding()
            try Task.checkCancellation()
            usedModel = true
            let query = try await embedder.encode(question)
            try Task.checkCancellation()
            try validate(query)
            var hits: [SemanticHit] = []
            for source in eligible {
                try Task.checkCancellation()
                let vectors: [[Float]]
                if let stored = cachedVectors(for: source, dimension: query[0].count) {
                    vectors = stored
                } else {
                    vectors = try await embedder.encode(source.section + ": " + source.text)
                    try Task.checkCancellation()
                    try validate(vectors, dimension: query[0].count)
                    entries[source.id] = Entry(revision: source.revision, vectors: vectors)
                    dirty = true
                    changed += 1
                    if changed % 16 == 0 { try persistIfNeeded() }
                }
                let score = query.flatMap { q in vectors.compactMap { v -> Float? in
                    guard q.count == v.count else { return nil }
                    return vDSP.dot(q, v)
                }}.max() ?? -1
                // A nearest neighbour always exists. Require some similarity before offering evidence.
                if score >= 0.35 { hits.append(SemanticHit(sourceID: source.id, score: score)) }
            }
            try persistIfNeeded()
            await embedder.release()
            return hits.sorted { $0.score == $1.score ? $0.sourceID < $1.sourceID : $0.score > $1.score }
        } catch {
            // Completed passages are reusable; an interrupted passage is never committed.
            try? persistIfNeeded()
            if usedModel { await embedder.release() }
            throw error
        }
    }

    private func synchronize(library: [ChatSource]) -> [String: String] {
        if !opened {
            if let data = try? Data(contentsOf: file), let stored = try? JSONDecoder().decode(Cache.self, from: data),
               stored.model == cacheIdentity { entries = stored.entries }
            opened = true
        }
        let current = Dictionary(uniqueKeysWithValues: library.map { ($0.id, $0.revision) })
        let previousCount = entries.count
        entries = entries.filter { current[$0.key] == $0.value.revision }
        if entries.count != previousCount { dirty = true }
        return current
    }

    private func cachedVectors(for source: ChatSource, dimension: Int? = nil) -> [[Float]]? {
        guard let stored = entries[source.id], stored.revision == source.revision,
              (try? validate(stored.vectors, dimension: dimension)) != nil else { return nil }
        return stored.vectors
    }

    private func validate(_ vectors: [[Float]], dimension: Int? = nil) throws {
        guard !vectors.isEmpty, vectors.allSatisfy({ vector in
            vector.count == (dimension ?? vectors.first?.count) && !vector.isEmpty && vector.allSatisfy(\.isFinite) && abs(vDSP.dot(vector, vector) - 1) < 0.02
        }) else { throw AIError.message("Meaning-based search returned invalid vectors. Retry processing.") }
    }
    private func persistIfNeeded() throws {
        guard dirty else { return }
        var root = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try root.setResourceValues(values)
        try JSONEncoder().encode(Cache(model: cacheIdentity, entries: entries)).write(to: file, options: .atomic)
        dirty = false
    }
    func release() async { await embedder.release() }

    nonisolated static func merge(keyword: [ChatSource], semantic: [SemanticHit], candidates: [ChatSource]) -> [ChatSource] {
        let byID = Dictionary(uniqueKeysWithValues: candidates.map { ($0.id, $0) })
        var scores: [String: Double] = [:]
        // Reciprocal rank fusion preserves exact-term evidence and adds paraphrased matches.
        for (rank, source) in keyword.enumerated() where byID[source.id] != nil {
            scores[source.id, default: 0] += 1 / Double(60 + rank + 1)
        }
        for (rank, hit) in semantic.enumerated() where byID[hit.sourceID] != nil {
            scores[hit.sourceID, default: 0] += 1 / Double(60 + rank + 1)
        }
        return scores.keys.sorted {
            scores[$0] == scores[$1] ? $0 < $1 : scores[$0]! > scores[$1]!
        }.compactMap { byID[$0] }
    }
}
