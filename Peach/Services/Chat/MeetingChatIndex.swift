import Foundation
import SQLite3

// Confined to MeetingChatIndex. Keeping the handle in its owner also closes it on teardown.
nonisolated private final class ChatSearchDatabase {
    var handle: OpaquePointer?
    init(path: String) throws {
        guard sqlite3_open(path, &handle) == SQLITE_OK else { throw AIError.message("The local search index could not open.") }
    }
    deinit { sqlite3_close(handle) }
}
nonisolated struct ChatSearchResult: Sendable {
    var sources: [ChatSource]
    var notice: String?
    var directAnswer: String?
}
nonisolated struct ChatActionTally: Sendable {
    var title: String
    var open: Int
    var completed: Int
    var source: ChatSource
    var total: Int { open + completed }
}
actor MeetingChatIndex: MeetingChatRetrieving {
    private let url: URL
    private let semantic: MeetingSemanticSearch?
    private var database: ChatSearchDatabase?
    private var indexed: [String: ChatSource] = [:]
    private var library: [ChatMeetingRevision]?
    private var orderedSources: [ChatSource] = []
    init(url: URL, semantic: MeetingSemanticSearch? = nil) { self.url = url; self.semantic = semantic }
    func release() async { await semantic?.release() }

    nonisolated static func sources(for meetings: [Meeting]) -> [ChatSource] {
        var result: [ChatSource] = []
        for meeting in meetings {
            func add(_ section: String, _ key: String, _ text: String, passage: TranscriptSegment? = nil) {
                let words = text.split(whereSeparator: \.isWhitespace)
                var chunks: [String] = []; var chunk = ""
                for word in words {
                    if chunk.count + word.count > 900 && !chunk.isEmpty { chunks.append(chunk); chunk = "" }
                    chunk += (chunk.isEmpty ? "" : " ") + word
                }
                if !chunk.isEmpty { chunks.append(chunk) }
                for (index, text) in chunks.enumerated() {
                    let id = "\(meeting.id)/\(key)/\(index)"
                    result.append(ChatSource(id: id, meetingID: meeting.id, meetingTitle: meeting.title,
                        section: section, passageID: passage?.id, timestamp: passage?.timestamp, text: text,
                        revision: ChatSource.revision(of: meeting.title + section + text + (meeting.recordedAt?.description ?? meeting.date))))
                }
            }
            add("Summary", "summary", meeting.summary)
            add("Personal notes", "notes", meeting.personalNotes)
            for passage in meeting.transcript { add("Transcript", passage.id.uuidString, passage.speaker + ": " + passage.text, passage: passage) }
            for decision in meeting.ai?.decisions ?? [] { add("Decisions", decision.id.uuidString, decision.text) }
            for action in meeting.actionItems {
                add("Action items", action.id.uuidString, "\(action.isComplete ? "Completed" : "Open"): \(action.title). Owner: \(action.owner.isEmpty ? "Unassigned" : action.owner). Deadline: \(action.deadline ?? "Not specified").")
            }
            let openCount = meeting.actionItems.filter { !$0.isComplete }.count
            let doneCount = meeting.actionItems.filter(\.isComplete).count
            add("Action counts", "action-counts", meeting.actionItems.isEmpty ? "No action items are saved for this meeting."
                : "Saved action items: \(openCount) open, \(doneCount) completed, \(meeting.actionItems.count) total.")
        }
        return result
    }

    private nonisolated static func isUsefulForRetrieval(_ source: ChatSource) -> Bool {
        guard source.section == "Transcript" else { return true }
        // Apple speech results can contain a single dangling word. Keep the canonical source
        // for old citations, but don't spend answer context on "He" or "And" in isolation.
        // This is deliberately not a minimum word count: "2006", names, and "No" can be facts.
        let body: Substring
        if source.id.hasSuffix("/0"), let speakerEnd = source.text.firstIndex(of: ":") {
            body = source.text[source.text.index(after: speakerEnd)...]
        } else { body = source.text[...] }
        let words = body.lowercased().split { !$0.isLetter && !$0.isNumber }
        let fragments: Set<Substring> = ["a", "an", "the", "and", "or", "but", "so", "to", "of", "in", "on", "at",
            "for", "with", "from", "by", "as", "than", "if", "then", "that", "this", "these", "those", "it", "its",
            "i", "me", "my", "we", "us", "our", "you", "your", "he", "him", "his", "she", "her", "they", "them",
            "their", "is", "are", "was", "were", "be", "been", "being", "uh", "um", "erm", "hmm"]
        return words.contains { !fragments.contains($0) }
    }

    // Action answers are written from saved structured data, never by echoing indexed source text.
    nonisolated static func tallies(meetings: [Meeting], counts: [ChatSource]) -> [ChatActionTally] {
        let byMeeting = Dictionary(counts.map { ($0.meetingID, $0) }, uniquingKeysWith: { first, _ in first })
        return meetings.compactMap { meeting in
            guard let source = byMeeting[meeting.id] else { return nil }
            return ChatActionTally(title: displayTitle(meeting.title), open: meeting.actionItems.filter { !$0.isComplete }.count,
                                   completed: meeting.actionItems.filter(\.isComplete).count, source: source)
        }
    }
    nonisolated static func displayTitle(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled meeting" : trimmed
    }
    private nonisolated static func scopePhrase(_ tallies: [ChatActionTally]) -> String {
        tallies.count == 1 ? "\u{201C}\(tallies[0].title)\u{201D}" : "these \(tallies.count) meetings"
    }
    private nonisolated static func meetingsPhrase(_ meetings: [Meeting]) -> String {
        meetings.count == 1 ? "\u{201C}\(displayTitle(meetings[0].title))\u{201D}" : "these \(meetings.count) meetings"
    }
    private nonisolated static func savedPhrase(_ total: Int) -> String {
        "\(total) saved action item\(total == 1 ? "" : "s")"
    }
    private nonisolated static func sentence(_ text: String) -> String {
        guard let first = text.first else { return text }
        return String(first).uppercased() + text.dropFirst()
    }
    private nonisolated static func citations(_ tallies: [ChatActionTally]) -> String {
        tallies.indices.map { "[s\($0 + 1)]" }.joined(separator: " ")
    }
    nonisolated static func countAnswer(_ tallies: [ChatActionTally]) -> String {
        let open = tallies.reduce(0) { $0 + $1.open }
        let completed = tallies.reduce(0) { $0 + $1.completed }
        guard open + completed > 0 else { return "No action items are saved yet in \(scopePhrase(tallies)). \(citations(tallies))" }
        let lead = sentence("\(scopePhrase(tallies)) \(tallies.count == 1 ? "has" : "have") \(savedPhrase(open + completed)): \(open) open, \(completed) completed. \(citations(tallies))")
        guard tallies.count > 1 else { return lead }
        // Only meetings that actually hold items earn a line; zero rows are noise, not an answer.
        let lines = tallies.enumerated().filter { $0.element.total > 0 }
            .map { "\($0.element.title) \u{2014} \($0.element.open) open, \($0.element.completed) completed. [s\($0.offset + 1)]" }
        return lines.isEmpty ? lead : lead + "\n\n" + lines.joined(separator: "\n")
    }
    nonisolated static func emptyActionAnswer(_ tallies: [ChatActionTally], wantsCompleted: Bool) -> String {
        let total = tallies.reduce(0) { $0 + $1.total }
        let label = wantsCompleted ? "completed" : "open"
        guard total > 0 else {
            return "No action items are saved yet in \(scopePhrase(tallies)), so there are no \(label) ones to list. Add action items from a meeting\u{2019}s detail screen and ask again. \(citations(tallies))"
        }
        return "No \(label) action items. All \(savedPhrase(total)) in \(scopePhrase(tallies)) \(total == 1 ? "is" : "are") marked \(wantsCompleted ? "open" : "complete"). \(citations(tallies))"
    }
    private func execute(_ sql: String, values: [String] = []) throws -> [String] {
        guard let db = database?.handle else { throw AIError.message("Search is unavailable.") }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw AIError.message("The local search index needs rebuilding.") }
        defer { sqlite3_finalize(statement) }
        for (offset, value) in values.enumerated() {
            _ = value.withCString { sqlite3_bind_text(statement, Int32(offset + 1), $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        }
        var rows: [String] = []
        while true {
            let status = sqlite3_step(statement)
            if status == SQLITE_DONE { return rows }
            guard status == SQLITE_ROW else { throw AIError.message("Couldn’t update local search. Check available storage and retry.") }
            if let text = sqlite3_column_text(statement, 0) { rows.append(String(cString: text)) }
        }
    }
    func update(_ meetings: [Meeting]) throws {
        try Task.checkCancellation()
        let revision = meetings.map(ChatMeetingRevision.init)
        guard library != revision else { return }
        let sources = Self.sources(for: meetings)
        do { try synchronize(sources); library = revision; orderedSources = sources }
        catch { database = nil; indexed = [:]; library = nil; orderedSources = []; throw error }
    }
    func prepare(_ meetings: [Meeting]) async throws {
        try update(meetings)
        guard let semantic else { return }
        let sourceRevision = library
        let all = orderedSources
        let candidates = all.filter { $0.section != "Action counts" && Self.isUsefulForRetrieval($0) }
        try await semantic.prepare(candidates: candidates, library: all)
        try Task.checkCancellation()
        guard library == sourceRevision else { throw CancellationError() }
    }

    private func synchronize(_ sources: [ChatSource]) throws {
        if database == nil {
            var directory = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var values = URLResourceValues(); values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            // The cache is disposable; recreate it at launch, including after incompatible/corrupt versions.
            try? FileManager.default.removeItem(at: url)
            database = try ChatSearchDatabase(path: url.path)
            _ = try execute("CREATE VIRTUAL TABLE passages USING fts5(id UNINDEXED, meetingID UNINDEXED, title, body, tokenize='porter unicode61')")
        }
        let fresh = Dictionary(uniqueKeysWithValues: sources.map { ($0.id, $0) })
        _ = try execute("BEGIN")
        do {
            for (id, previous) in indexed where fresh[id]?.revision != previous.revision {
                try Task.checkCancellation()
                _ = try execute("DELETE FROM passages WHERE id = ?", values: [id])
            }
            for source in sources where indexed[source.id]?.revision != source.revision {
                try Task.checkCancellation()
                _ = try execute("INSERT INTO passages (id, meetingID, title, body) VALUES (?, ?, ?, ?)", values: [source.id, source.meetingID.uuidString, source.meetingTitle, source.text])
            }
            _ = try execute("COMMIT"); indexed = fresh
        } catch { _ = try? execute("ROLLBACK"); throw error }
    }
    nonisolated static func dateInterval(question: String, now: Date, calendar: Calendar = .current) -> DateInterval? {
        let text = question.lowercased()
        if let expression = try? NSRegularExpression(pattern: #"\b\d{4}-\d{2}-\d{2}\b"#) {
            let matches = expression.matches(in: text, range: NSRange(text.startIndex..., in: text))
            let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = calendar; formatter.timeZone = calendar.timeZone
            formatter.dateFormat = "yyyy-MM-dd"; formatter.isLenient = false
            let dates = matches.compactMap { Range($0.range, in: text).flatMap { formatter.date(from: String(text[$0])) } }
            if let first = dates.first, dates.count == matches.count,
               let end = calendar.date(byAdding: .day, value: 1, to: dates.last ?? first), end > first {
                return DateInterval(start: first, end: end)
            }
        }
        if text.contains("last month"), let day = calendar.date(byAdding: .month, value: -1, to: now) { return calendar.dateInterval(of: .month, for: day) }
        if text.contains("yesterday"), let day = calendar.date(byAdding: .day, value: -1, to: now) { return calendar.dateInterval(of: .day, for: day) }
        if text.contains("today") { return calendar.dateInterval(of: .day, for: now) }
        if text.contains("last week"), let day = calendar.date(byAdding: .weekOfYear, value: -1, to: now) { return calendar.dateInterval(of: .weekOfYear, for: day) }
        if text.contains("this week") { return calendar.dateInterval(of: .weekOfYear, for: now) }
        if text.contains("this month") { return calendar.dateInterval(of: .month, for: now) }
        return nil
    }
    func search(_ request: ChatRequest, reusingPreviousSources: Bool = false) async throws -> ChatSearchResult {
        try await search(request, reusingPreviousSources: reusingPreviousSources, beforeEmbedding: {})
    }

    func search(_ request: ChatRequest, reusingPreviousSources: Bool,
                beforeEmbedding: @escaping @Sendable () async throws -> Void) async throws -> ChatSearchResult {
        try Task.checkCancellation()
        try update(request.meetings)
        let all = orderedSources
        let range = Self.dateInterval(question: request.question, now: request.now)
        if range == nil, request.question.range(of: #"\b\d{4}-\d{2}-\d{2}\b"#, options: .regularExpression) != nil {
            return .init(sources: [], directAnswer: "Please use a valid date or date range in YYYY-MM-DD format.")
        }
        let meetings = request.meetings.filter { meeting in
            request.scope.includes(meeting.id) && (range == nil || meeting.recordedAt.map { $0 >= range!.start && $0 < range!.end } == true)
        }
        let eligible = Set(meetings.map(\.id))
        let scoped = all.filter { eligible.contains($0.meetingID) && Self.isUsefulForRetrieval($0) }
        if reusingPreviousSources,
           let previous = request.history.last(where: { !$0.isUser && $0.status == .complete }), !previous.sources.isEmpty {
            // History supplies IDs, never authoritative text. Rehydrate only currently eligible sources.
            let current = Dictionary(uniqueKeysWithValues: scoped.map { ($0.id, $0) })
            var seen = Set<String>()
            let cited = ChatCitationValidator.citedSources(in: previous.text, sources: previous.sources).map(\.source)
            let sources = cited.compactMap { source -> ChatSource? in
                guard seen.insert(source.id).inserted else { return nil }
                return current[source.id]
            }
            guard !sources.isEmpty else {
                return .init(sources: [], directAnswer: "The sources for that earlier answer are no longer available in this scope. Ask about a current meeting or choose a different scope.")
            }
            let changed = sources != cited
            return .init(sources: Array(sources.prefix(12)), notice: changed
                ? "Using current saved content. Some sources from the earlier answer changed or are unavailable."
                : "Based on the saved sources from the earlier answer.")
        }
        let question = request.question.lowercased()
        let actionQuestion = ["action", "follow-up", "follow up", "task"].contains { question.contains($0) }
        let countQuestion = question.contains("how many") || question.contains("count")
        if actionQuestion && countQuestion {
            let counts = scoped.filter { $0.section == "Action counts" }
            if counts.count > 12 { return .init(sources: [], notice: nil, directAnswer: "Please select one meeting or a shorter date range so I can show sources for an accurate action count.") }
            let tallies = Self.tallies(meetings: meetings, counts: counts)
            guard !tallies.isEmpty else { return .init(sources: [], directAnswer: "I couldn’t find meetings in that scope.") }
            return .init(sources: tallies.map(\.source), directAnswer: Self.countAnswer(tallies))
        }
        var found: [ChatSource]
        var searchNotice = "Answers use saved content; text search may miss differently worded passages."
        if actionQuestion && ["open", "completed", "incomplete", "outstanding"].contains(where: { question.contains($0) }) {
            let wantsCompleted = question.contains("completed") && !question.contains("incomplete")
            found = scoped.filter { $0.section == "Action items" && $0.text.hasPrefix(wantsCompleted ? "Completed:" : "Open:") }
            if found.isEmpty {
                let counts = scoped.filter { $0.section == "Action counts" }
                guard counts.count <= 12 else { return .init(sources: [], directAnswer: "Please narrow this to one meeting or a shorter date range.") }
                let tallies = Self.tallies(meetings: meetings, counts: counts)
                guard !tallies.isEmpty else { return .init(sources: [], directAnswer: "I couldn’t find meetings in that scope.") }
                return .init(sources: tallies.map(\.source), directAnswer: Self.emptyActionAnswer(tallies, wantsCompleted: wantsCompleted))
            }
        } else if ["decision", "decide", "agreed", "agree on"].contains(where: { question.contains($0) }) {
            found = scoped.filter { $0.section == "Decisions" }
            // Generated decisions are the best evidence; without them, summaries and notes still describe outcomes.
            if found.isEmpty { found = scoped.filter { ["Summary", "Personal notes"].contains($0.section) } }
        } else if question.contains("summar") || question.contains("overview") {
            found = scoped.filter { $0.section == "Summary" }
            let represented = Set(found.map(\.meetingID))
            found += scoped.filter { !represented.contains($0.meetingID) && $0.section != "Action counts" }
        } else {
            let stop: Set<String> = ["the", "a", "an", "what", "did", "we", "about", "is", "are", "my", "me", "to", "of", "and", "in", "it", "that", "this", "was", "were", "do", "you", "can", "please", "meeting", "meetings", "recording", "recordings"]
            let previous = request.history.filter(\.isUser).suffix(2).map(\.text).joined(separator: " ")
            let terms = (request.question + " " + previous).lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 1 && !stop.contains($0) }
            let query = Array(Set(terms)).sorted().prefix(32).map { "\"\($0)\"" }.joined(separator: " OR ")
            if query.isEmpty { found = [] }
            else {
                // Filter scope inside SQL, before LIMIT, so other meetings cannot crowd out the chosen meeting.
                var sql = "SELECT id FROM passages WHERE passages MATCH ?"
                var values = ["body : (\(query))"]
                if case .meeting(let id) = request.scope { sql += " AND meetingID = ?"; values.append(id.uuidString) }
                sql += " ORDER BY bm25(passages, 0, 0, 0.25, 1)"
                func matches() throws -> [ChatSource] {
                    try execute(sql, values: values).compactMap { indexed[$0] }.filter {
                        eligible.contains($0.meetingID) && $0.section != "Action counts" && Self.isUsefulForRetrieval($0)
                    }
                }
                found = try matches()
                // A title locates a meeting; it doesn't make every passage evidence for a
                // specific question. Fall back to title matches only if its body has no hits.
                if found.isEmpty { values[0] = query; found = try matches() }
            }
            if let semantic {
                let candidates = scoped.filter { $0.section != "Action counts" }
                let sourceRevision = library
                do {
                    let recent = request.history.filter(\.isUser).suffix(2).map { String($0.text.prefix(1000)) }
                    let hits = try await semantic.search(question: ([String(request.question.prefix(4000))] + recent).joined(separator: "\n"),
                        candidates: candidates, library: all, beforeEmbedding: beforeEmbedding)
                    try Task.checkCancellation()
                    guard library == sourceRevision else { throw CancellationError() }
                    found = MeetingSemanticSearch.merge(keyword: found, semantic: hits, candidates: candidates)
                    searchNotice = "Answers use selected passages found by keyword and meaning-based search."
                } catch is CancellationError { throw CancellationError() }
                catch {
                    try Task.checkCancellation()
                    guard library == sourceRevision else { throw CancellationError() }
                    searchNotice = "Meaning-based search is unavailable. Using keyword matches only."
                }
            }
        }
        if found.isEmpty {
            guard !meetings.isEmpty else { return .init(sources: [], directAnswer: "I couldn’t find meetings in that scope.") }
            // An unprocessed recording indexes nothing but its action counts; say that rather than blaming the question.
            guard scoped.contains(where: { $0.section != "Action counts" }) else {
                return .init(sources: [], directAnswer: Self.sentence("\(Self.meetingsPhrase(meetings)) \(meetings.count == 1 ? "has no transcript or summary" : "have no transcripts or summaries") yet, so there is nothing for me to search. Open a meeting and tap Process recording to transcribe and summarize it, then ask again."))
            }
            return .init(sources: [], notice: searchNotice, directAnswer: "I couldn’t find relevant saved content for that question. Try a meeting name, a specific topic, or a different date range.")
        }
        let limit = 12
        let notice = searchNotice + (found.count > limit ? " This is not an exhaustive review. Narrow the question for more complete coverage." : "")
        return .init(sources: Array(found.prefix(limit)), notice: notice)
    }
}
