import Foundation
import Observation

@MainActor
@Observable
final class AssistantConversationViewModel {
    static let suggestions = [
        "Summarize my meetings this week",
        "What follow-ups are still open?",
        "What did we decide about local-first capture?"
    ]
    static let mockVoicePrompt = "What follow-ups are still open?"

    var draft: String
    private(set) var messages: [AssistantMessage]
    private(set) var phase: AssistantConversationPhase

    @ObservationIgnored private let service: any MeetingAssistantServiceProtocol
    @ObservationIgnored private let speakingDuration: Duration
    @ObservationIgnored private var meetings: [Meeting]
    @ObservationIgnored private var responseTask: Task<Void, Never>?

    var isDraftEmpty: Bool {
        draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var isBusy: Bool { phase == .thinking }

    init(
        service: any MeetingAssistantServiceProtocol,
        meetings: [Meeting] = [],
        messages: [AssistantMessage] = [],
        draft: String = "",
        phase: AssistantConversationPhase = .idle,
        speakingDuration: Duration = .seconds(1.2)
    ) {
        self.service = service
        self.meetings = meetings
        self.messages = messages
        self.draft = draft
        self.phase = phase
        self.speakingDuration = speakingDuration
    }

    func updateMeetings(_ meetings: [Meeting]) {
        self.meetings = meetings
    }

    func startListening() {
        guard phase != .thinking else { return }
        responseTask?.cancel()
        phase = .listening
    }

    func cancelListening() {
        guard phase == .listening else { return }
        phase = .idle
    }

    func toggleListening() {
        if phase == .listening {
            submit(Self.mockVoicePrompt)
        } else {
            startListening()
        }
    }

    func submitDraft() {
        submit(draft)
    }

    func submitSuggestion(_ suggestion: String) {
        submit(suggestion)
    }

    func submit(_ prompt: String) {
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPrompt.isEmpty, phase != .thinking else { return }

        responseTask?.cancel()
        draft = ""
        phase = .thinking
        messages.append(AssistantMessage(role: .user, text: trimmedPrompt))

        let meetingSnapshot = meetings
        responseTask = Task { [weak self, service, speakingDuration] in
            guard let self else { return }

            do {
                let response = try await service.answer(trimmedPrompt, using: meetingSnapshot)
                try Task.checkCancellation()
                messages.append(AssistantMessage(role: .assistant, text: response))
                phase = .speaking
                try await Task.sleep(for: speakingDuration)
                try Task.checkCancellation()
                phase = .idle
            } catch is CancellationError {
                return
            } catch {
                messages.append(
                    AssistantMessage(
                        role: .assistant,
                        text: "I couldn’t finish that mock response. Please try one of the suggested questions."
                    )
                )
                phase = .idle
            }
        }
    }

    func waitForResponse() async {
        let task = responseTask
        await task?.value
    }
}
