import Foundation

@MainActor
struct MockMeetingAssistantService: MeetingAssistantServiceProtocol {
    func answer(_ prompt: String, using meetings: [Meeting]) async throws -> String {
        let normalizedPrompt = prompt.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: .current
        )

        if normalizedPrompt.contains("follow-up")
            || normalizedPrompt.contains("follow up")
            || normalizedPrompt.contains("action") {
            return followUpAnswer(from: meetings)
        }

        if normalizedPrompt.contains("local-first")
            || normalizedPrompt.contains("local first")
            || normalizedPrompt.contains("local") {
            return localFirstAnswer(from: meetings)
        }

        if normalizedPrompt.contains("summar")
            || normalizedPrompt.contains("this week") {
            return summaryAnswer(from: meetings)
        }

        return "I can currently summarize your meetings, find open follow-ups, or recall the local-first discussion. Try one of the suggested questions."
    }

    private func summaryAnswer(from meetings: [Meeting]) -> String {
        guard !meetings.isEmpty else {
            return "There are no saved meetings to summarize yet. Start a mock recording with the plus button, then save it to your meeting memory."
        }

        let summaries = meetings.prefix(3).map { meeting in
            "\(meeting.title): \(meeting.summary)"
        }

        return "Here’s the current mock summary across \(meetings.count) saved meeting\(meetings.count == 1 ? "" : "s"):\n\n"
            + summaries.joined(separator: "\n\n")
    }

    private func followUpAnswer(from meetings: [Meeting]) -> String {
        let openItems = meetings.flatMap { meeting in
            meeting.actionItems
                .filter { !$0.isComplete }
                .map { item in "• \(item.title) — \(item.owner) (\(meeting.title))" }
        }

        guard !openItems.isEmpty else {
            return "I couldn’t find any open follow-ups in your saved meetings."
        }

        return "I found \(openItems.count) open follow-up\(openItems.count == 1 ? "" : "s"):\n\n"
            + openItems.prefix(6).joined(separator: "\n")
    }

    private func localFirstAnswer(from meetings: [Meeting]) -> String {
        let matchingMeetings = meetings.filter { meeting in
            let searchableText = [
                meeting.title,
                meeting.summary,
                meeting.personalNotes,
                meeting.transcript.map(\.text).joined(separator: " ")
            ].joined(separator: " ")

            return searchableText.localizedCaseInsensitiveContains("local")
        }

        guard !matchingMeetings.isEmpty else {
            return "I couldn’t find a local-first discussion in the current mock meetings. Try asking for a summary or open follow-ups instead."
        }

        let recollections = matchingMeetings.prefix(3).map { meeting in
            "• \(meeting.title): \(meeting.summary)"
        }

        return "The local-first discussion appears in \(matchingMeetings.count) saved meeting\(matchingMeetings.count == 1 ? "" : "s"). The recurring direction was to keep capture and processing private on-device, then validate the complete capture-to-transcript experience.\n\n"
            + recollections.joined(separator: "\n")
    }
}
