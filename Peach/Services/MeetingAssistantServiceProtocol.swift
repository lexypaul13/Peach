import Foundation

@MainActor
protocol MeetingAssistantServiceProtocol {
    func answer(_ prompt: String, using meetings: [Meeting]) async throws -> String
}
