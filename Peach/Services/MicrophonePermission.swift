import AVFoundation
import Observation

enum MicrophoneAccess { case undetermined, granted, denied, restricted }

@MainActor protocol MicrophonePermissionServing {
    var status: MicrophoneAccess { get }
    func request() async -> Bool
}

@MainActor struct LiveMicrophonePermission: MicrophonePermissionServing {
    var status: MicrophoneAccess {
        #if os(iOS) || os(visionOS)
        switch AVAudioApplication.shared.recordPermission {
        case .granted: .granted
        case .denied: .denied
        case .undetermined: .undetermined
        @unknown default: .restricted
        }
        #else
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .granted
        case .denied: .denied
        case .notDetermined: .undetermined
        case .restricted: .restricted
        @unknown default: .restricted
        }
        #endif
    }
    func request() async -> Bool { await LocalAudioRecorder.requestPermission() }
}

@MainActor @Observable final class MicrophonePermissionModel {
    private(set) var status: MicrophoneAccess
    private(set) var requesting = false
    @ObservationIgnored private let service: any MicrophonePermissionServing
    init(service: any MicrophonePermissionServing) {
        self.service = service
        status = service.status
    }
    func refresh() { status = service.status }
    func request() async {
        refresh()
        guard !requesting, status == .undetermined else { return }
        requesting = true
        defer { requesting = false }
        _ = await service.request()
        refresh()
    }
}
