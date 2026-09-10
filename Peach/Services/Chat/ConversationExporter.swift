import Foundation
import CoreGraphics
import CoreText

nonisolated enum ConversationExportFormat: String, CaseIterable, Identifiable, Sendable {
    case pdf, markdown
    var id: String { rawValue }
    var title: String { self == .pdf ? "PDF" : "Markdown" }
    var fileExtension: String { self == .pdf ? "pdf" : "md" }
}

nonisolated struct ConversationExportSnapshot: Identifiable, Sendable {
    struct Message: Sendable {
        let speaker: String
        let date: Date
        let text: String
        let note: String?
    }
    struct Source: Sendable {
        let number: Int
        let label: String
        let text: String
        let state: String?
    }
    private struct SourceKey: Hashable {
        let meetingID: UUID
        let id: String
        let revision: String
    }
    let id = UUID()
    let title: String
    let scope: String
    let createdAt: Date
    let updatedAt: Date
    let messages: [Message]
    let sources: [Source]

    init(conversation: MeetingConversation, meetings: [Meeting]) {
        title = conversation.title
        createdAt = conversation.createdAt; updatedAt = conversation.updatedAt
        if case .meeting(let id) = conversation.scope {
            scope = meetings.first { $0.id == id }?.title ?? "Unavailable meeting"
        } else { scope = "All meetings" }
        let referencedMeetings = Set(conversation.messages.flatMap(\.sources).map(\.meetingID))
        let current = Dictionary(MeetingChatIndex.sources(for: meetings.filter { referencedMeetings.contains($0.id) })
            .map { ($0.id, $0.revision) }, uniquingKeysWith: { first, _ in first })
        var references: [Source] = []
        var numbers: [SourceKey: Int] = [:]
        var exported: [Message] = []
        for message in conversation.messages {
            let text: String
            if message.isUser {
                text = message.text
            } else if let recovered = ChatResponsePolicy.recoveredNoEvidenceAnswer(message) {
                text = recovered
            } else if message.status != .complete {
                text = message.status == .failed ? "[No completed answer — failed]" : "[No completed answer — interrupted]"
            } else {
                // Each answer has its own source numbering. Translate only assistant
                // references into one document-wide namespace, preserving revisions.
                text = message.text.replacing(/\[s(\d+)\]/) { match in
                    guard let number = Int(match.output.1), number > 0, number <= message.sources.count else {
                        return "[Source unavailable]"
                    }
                    let source = message.sources[number - 1]
                    let key = SourceKey(meetingID: source.meetingID, id: source.id, revision: source.revision)
                    if let existing = numbers[key] { return "[\(existing)]" }
                    let next = references.count + 1
                    numbers[key] = next
                    let state: String?
                    if let revision = current[source.id] {
                        state = revision == source.revision ? nil : "Source changed since this answer"
                    } else {
                        state = "Source unavailable in the current library"
                    }
                    references.append(Source(number: next, label: source.label, text: source.text, state: state))
                    return "[\(next)]"
                }
            }
            let note = !message.isUser && message.status == .complete ? ChatResponsePolicy.coverageNote(for: message.notice) : nil
            exported.append(Message(speaker: message.isUser ? "You" : "Peach", date: message.createdAt, text: text, note: note))
        }
        messages = exported; sources = references
    }
}

nonisolated protocol ConversationExporting: Sendable {
    func export(_ snapshot: ConversationExportSnapshot, format: ConversationExportFormat) async throws -> URL
}

nonisolated enum ConversationExportError: LocalizedError {
    case empty, rendering
    var errorDescription: String? {
        switch self {
        case .empty: "There are no messages to export."
        case .rendering: "The document couldn’t be created. Please try again."
        }
    }
}

nonisolated struct LocalConversationExporter: ConversationExporting {
    let directory: URL
    init(directory: URL = URL.cachesDirectory.appendingPathComponent("Peach/ChatExports", isDirectory: true)) {
        self.directory = directory
    }

    @concurrent func export(_ snapshot: ConversationExportSnapshot, format: ConversationExportFormat) async throws -> URL {
        try Task.checkCancellation()
        guard !snapshot.messages.isEmpty else { throw ConversationExportError.empty }
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        try cleanup(olderThan: Date().addingTimeInterval(-86_400))
        let stem = snapshot.title.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }.prefix(10).joined(separator: "-")
        let name = (stem.isEmpty ? "Peach-conversation" : String(stem.prefix(80))) + "-" + UUID().uuidString
        let url = directory.appendingPathComponent(name).appendingPathExtension(format.fileExtension)
        do {
            switch format {
            case .markdown: try Data(Self.markdown(snapshot).utf8).write(to: url, options: .atomic)
            case .pdf: try Self.pdf(snapshot, to: url)
            }
            try Task.checkCancellation()
            return url
        } catch {
            try? manager.removeItem(at: url)
            throw error
        }
    }

    func cleanup(olderThan cutoff: Date) throws {
        for url in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey]) {
            let values = try url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey])
            if values.isRegularFile == true, let date = values.contentModificationDate, date < cutoff {
                try FileManager.default.removeItem(at: url)
            }
        }
    }

    static func date(_ value: Date) -> String { value.formatted(.iso8601) }
    private static func heading(_ value: String) -> String {
        value.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
    }
    static func markdown(_ snapshot: ConversationExportSnapshot) -> String {
        var parts = ["# \(heading(snapshot.title))", "Scope: \(heading(snapshot.scope))\n\nCreated: \(date(snapshot.createdAt))\n\nUpdated: \(date(snapshot.updatedAt))"]
        for message in snapshot.messages {
            parts.append("## \(message.speaker) · \(date(message.date))\n\n\(message.text)" + (message.note.map { "\n\n*\($0)*" } ?? ""))
        }
        if !snapshot.sources.isEmpty {
            parts.append("## Sources\n\nExcerpts as saved with the answers.")
            for source in snapshot.sources {
                let excerpt = source.text.components(separatedBy: .newlines).map { "> " + $0 }.joined(separator: "\n")
                parts.append("### [\(source.number)] \(heading(source.label))\n\n" + (source.state.map { $0 + "\n\n" } ?? "") + excerpt)
            }
        }
        return parts.joined(separator: "\n\n") + "\n"
    }

    private static func pdf(_ snapshot: ConversationExportSnapshot, to url: URL) throws {
        let document = NSMutableAttributedString(string: "")
        let ink = CGColor(gray: 0.08, alpha: 1)
        let brown = CGColor(red: 0.40, green: 0.27, blue: 0.18, alpha: 1)
        func append(_ text: String, size: CGFloat = 12, bold: Bool = false, color: CGColor? = nil) {
            document.append(NSAttributedString(string: text + "\n\n", attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName((bold ? "Helvetica-Bold" : "Helvetica") as CFString, size, nil),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color ?? ink
            ]))
        }
        append(snapshot.title, size: 25, bold: true, color: brown)
        append("Scope: \(snapshot.scope)\nCreated: \(date(snapshot.createdAt))\nUpdated: \(date(snapshot.updatedAt))", size: 10)
        for message in snapshot.messages {
            append("\(message.speaker) · \(date(message.date))", size: 13, bold: true, color: brown)
            append(message.text)
            if let note = message.note { append(note, size: 10, color: brown) }
        }
        if !snapshot.sources.isEmpty {
            append("Sources", size: 20, bold: true, color: brown)
            append("Excerpts as saved with the answers.", size: 10)
            for source in snapshot.sources {
                append("[\(source.number)] \(source.label)", size: 12, bold: true)
                if let state = source.state { append(state, size: 10, color: brown) }
                append(source.text)
            }
        }
        var page = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let consumer = CGDataConsumer(url: url as CFURL),
              let context = CGContext(consumer: consumer, mediaBox: &page, [kCGPDFContextTitle: snapshot.title] as CFDictionary) else {
            throw ConversationExportError.rendering
        }
        defer { context.closePDF() }
        let setter = CTFramesetterCreateWithAttributedString(document)
        let area = CGPath(rect: page.insetBy(dx: 44, dy: 54), transform: nil)
        var offset = 0; var pageNumber = 1
        while offset < document.length {
            try Task.checkCancellation()
            let frame = CTFramesetterCreateFrame(setter, CFRange(location: offset, length: 0), area, nil)
            let visible = CTFrameGetVisibleStringRange(frame)
            guard visible.length > 0 else { throw ConversationExportError.rendering }
            context.beginPDFPage(nil)
            CTFrameDraw(frame, context)
            let footer = NSAttributedString(string: "Peach · \(pageNumber)", attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 9, nil),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): brown
            ])
            context.textPosition = CGPoint(x: 44, y: 28)
            CTLineDraw(CTLineCreateWithAttributedString(footer), context)
            context.endPDFPage()
            offset += visible.length; pageNumber += 1
        }
    }
}
