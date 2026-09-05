import Foundation

@MainActor
protocol MeetingProcessingProtocol: AnyObject {
    var phases: [MeetingProcessingPhase] { get }
    func waitForNextPhase() async throws
}
