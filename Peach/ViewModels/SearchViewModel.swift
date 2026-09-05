import Foundation
import Observation

@MainActor
@Observable
final class SearchViewModel {
    var query = ""
    private(set) var meetings: [Meeting]

    init(meetings: [Meeting]) {
        self.meetings = meetings
    }

    var results: [Meeting] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else { return meetings }

        return meetings.filter { meeting in
            [
                meeting.title,
                meeting.summary,
                meeting.personalNotes,
                meeting.transcript.map(\.text).joined(separator: " ")
            ]
            .joined(separator: " ")
            .localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    func updateMeetings(_ meetings: [Meeting]) {
        self.meetings = meetings
    }

    func clear() {
        query = ""
    }
}
