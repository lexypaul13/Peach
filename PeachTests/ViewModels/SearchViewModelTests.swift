import Foundation
import Testing
@testable import Peach

@MainActor
struct SearchViewModelTests {
    @Test
    func searchMatchesTitleNotesAndTranscriptCaseInsensitively() {
        var transcriptMatch = TestFixtures.meeting(
            id: UUID(uuidString: "EEEEEEEE-EEEE-EEEE-EEEE-EEEEEEEEEEEE")!,
            title: "Studio sync"
        )
        transcriptMatch.transcript = [
            TranscriptSegment(speaker: "ALEX", timestamp: "00:01", text: "Local-first capture")
        ]
        let notesMatch = Meeting(
            id: UUID(uuidString: "FFFFFFFF-FFFF-FFFF-FFFF-FFFFFFFFFFFF")!,
            title: "Planning",
            date: "TODAY",
            duration: "5 MIN",
            summary: "Summary",
            personalNotes: "Follow up with Maya",
            isPinned: false,
            attachments: [],
            transcript: [],
            actionItems: []
        )
        let viewModel = SearchViewModel(meetings: [transcriptMatch, notesMatch])

        viewModel.query = "LOCAL-FIRST"
        #expect(viewModel.results.map(\.id) == [transcriptMatch.id])

        viewModel.query = "maya"
        #expect(viewModel.results.map(\.id) == [notesMatch.id])
    }

    @Test
    func whitespaceQueryShowsAllMeetingsAndClearResetsQuery() {
        let meetings = [TestFixtures.meeting()]
        let viewModel = SearchViewModel(meetings: meetings)

        viewModel.query = "   "
        #expect(viewModel.results == meetings)

        viewModel.clear()
        #expect(viewModel.query.isEmpty)
    }
}
