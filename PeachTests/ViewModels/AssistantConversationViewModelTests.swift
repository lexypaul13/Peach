import Foundation
import Testing
@testable import Peach

@MainActor
struct AssistantConversationViewModelTests {
    @Test
    func typedQuestionAddsBothMessagesAndUsesCurrentMeetings() async throws {
        let service = CapturingAssistantService(response: "A grounded answer")
        let meetings = [TestFixtures.meeting()]
        let viewModel = AssistantConversationViewModel(
            service: service,
            meetings: meetings,
            draft: "  Summarize my meetings this week  ",
            speakingDuration: .zero
        )

        viewModel.submitDraft()
        await viewModel.waitForResponse()

        #expect(service.prompts == ["Summarize my meetings this week"])
        #expect(service.meetingSnapshots == [meetings])
        #expect(viewModel.messages.map(\.role) == [.user, .assistant])
        #expect(viewModel.messages.map(\.text) == ["Summarize my meetings this week", "A grounded answer"])
        #expect(viewModel.draft.isEmpty)
        #expect(viewModel.phase == .idle)
    }

    @Test
    func microphoneRequiresTwoTapsBeforeSubmittingMockPrompt() async {
        let service = CapturingAssistantService(response: "Open tasks")
        let viewModel = AssistantConversationViewModel(
            service: service,
            meetings: [TestFixtures.meeting()],
            speakingDuration: .zero
        )

        viewModel.toggleListening()
        #expect(viewModel.phase == .listening)
        #expect(service.prompts.isEmpty)

        viewModel.toggleListening()
        await viewModel.waitForResponse()

        #expect(service.prompts == [AssistantConversationViewModel.mockVoicePrompt])
        #expect(viewModel.messages.first?.text == AssistantConversationViewModel.mockVoicePrompt)
        #expect(viewModel.phase == .idle)
    }

    @Test
    func emptyAndBusySubmissionsDoNotCreateDuplicateQuestions() async {
        let service = CapturingAssistantService(response: "Answer")
        let viewModel = AssistantConversationViewModel(
            service: service,
            speakingDuration: .zero
        )

        viewModel.submit("   ")
        #expect(viewModel.messages.isEmpty)

        viewModel.submit("First question")
        viewModel.submit("Duplicate question")
        await viewModel.waitForResponse()

        #expect(service.prompts == ["First question"])
        #expect(viewModel.messages.filter { $0.role == .user }.count == 1)
    }

    @Test
    func updatingMeetingSnapshotChangesTheNextAnswerInputWithoutClearingHistory() async {
        let service = CapturingAssistantService(response: "Answer")
        let viewModel = AssistantConversationViewModel(
            service: service,
            meetings: [],
            speakingDuration: .zero
        )

        viewModel.submit("First")
        await viewModel.waitForResponse()
        viewModel.updateMeetings([TestFixtures.meeting()])
        viewModel.submit("Second")
        await viewModel.waitForResponse()

        #expect(service.meetingSnapshots.map(\.count) == [0, 1])
        #expect(viewModel.messages.count == 4)
    }
}

@MainActor
private final class CapturingAssistantService: MeetingAssistantServiceProtocol {
    private(set) var prompts: [String] = []
    private(set) var meetingSnapshots: [[Meeting]] = []
    let response: String

    init(response: String) {
        self.response = response
    }

    func answer(_ prompt: String, using meetings: [Meeting]) async throws -> String {
        prompts.append(prompt)
        meetingSnapshots.append(meetings)
        return response
    }
}
