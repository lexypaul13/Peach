import Foundation
import Testing
@testable import Peach

@MainActor
struct MockMeetingAssistantServiceTests {
    private let service = MockMeetingAssistantService()

    @Test
    func summaryUsesCurrentMeetingTitlesAndSummaries() async throws {
        let answer = try await service.answer(
            "Summarize my meetings this week",
            using: MeetingMockData.recentMeetings
        )

        #expect(answer.contains(MeetingMockData.recentMeetings[0].title))
        #expect(answer.contains(MeetingMockData.recentMeetings[0].summary))
    }

    @Test
    func followUpsIncludeIncompleteItemsAndExcludeCompletedItems() async throws {
        let answer = try await service.answer(
            "What follow-ups are still open?",
            using: MeetingMockData.recentMeetings
        )

        #expect(answer.contains("Share revised recording prototype"))
        #expect(answer.contains("Archive the old onboarding deck") == false)
    }

    @Test
    func localFirstAnswerUsesMatchingMeetingMemory() async throws {
        let answer = try await service.answer(
            "What did we decide about local-first capture?",
            using: MeetingMockData.recentMeetings
        )

        #expect(answer.localizedCaseInsensitiveContains("local-first"))
        #expect(answer.contains(MeetingMockData.recentMeetings[0].title))
    }

    @Test
    func unsupportedQuestionsExplainTheAvailableCategories() async throws {
        let answer = try await service.answer("What is the weather?", using: [])

        #expect(answer.contains("summarize your meetings"))
        #expect(answer.contains("open follow-ups"))
        #expect(answer.contains("local-first"))
    }
}
