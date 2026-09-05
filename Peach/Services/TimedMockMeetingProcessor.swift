import Foundation

@MainActor
final class TimedMockMeetingProcessor: MeetingProcessingProtocol {
    let phases: [MeetingProcessingPhase] = [
        .transcribing,
        .summarizing,
        .extractingActions,
        .complete
    ]

    private let delay: Duration

    init(delay: Duration = .seconds(1.2)) {
        self.delay = delay
    }

    func waitForNextPhase() async throws {
        try await Task.sleep(for: delay)
    }
}
