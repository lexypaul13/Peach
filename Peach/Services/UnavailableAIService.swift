import Foundation

@MainActor struct UnavailableAIService: MeetingAssistantServiceProtocol {
    func answer(_ prompt: String, using meetings: [Meeting]) async throws -> String {
        throw UnavailableAIError()
    }
}
struct UnavailableAIError: Error, LocalizedError {
    var errorDescription: String? { "On-device AI is not available yet. Your recordings and notes stay on this device." }
}
@MainActor final class UnavailableMeetingProcessor: MeetingProcessingProtocol {
    let phases: [MeetingProcessingPhase] = []
    func waitForNextPhase() async throws { throw UnavailableAIError() }
}
