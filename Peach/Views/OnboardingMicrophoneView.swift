import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct OnboardingMicrophoneView: View {
    @State private var permission: MicrophonePermissionModel
    @State private var requestPending = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    init(service: any MicrophonePermissionServing) {
        _permission = State(initialValue: MicrophonePermissionModel(service: service))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Microphone access", systemImage: "mic")
                .font(.meetingDisplay(22, relativeTo: .title3)).accessibilityAddTraits(.isHeader)
            Text("Allow Peach to hear the people in your meetings. Recording starts only when you tap Record, and your audio stays on this device.")
                .font(.meetingDisplay(17, relativeTo: .body))
            switch permission.status {
            case .granted:
                Label("Microphone ready", systemImage: "checkmark.circle")
                    .accessibilityIdentifier("microphone-ready")
            case .undetermined:
                Button { requestPending = true } label: {
                    HStack {
                        if permission.requesting { ProgressView() }
                        Text("Allow microphone")
                    }.frame(minHeight: 44)
                }
                .disabled(requestPending || permission.requesting)
                .accessibilityIdentifier("onboarding-microphone")
                Text("You can also allow access when you make your first recording.")
                    .font(.meetingDisplay(15, relativeTo: .footnote))
            case .denied:
                Text("Microphone access is off. Allow it in Settings to record meetings. You can still use your saved library.")
                Button("Open Settings", systemImage: "gearshape") { openSettings() }
                    .frame(minHeight: 44).accessibilityIdentifier("microphone-settings")
            case .restricted:
                Text("Microphone access is restricted on this device. Check device restrictions or contact your administrator. Your saved library is still available.")
            }
        }
        .font(.meetingDisplay(17, relativeTo: .body))
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(MeetingPalette.brown.opacity(0.12), in: .rect(cornerRadius: 20))
        .task(id: requestPending) {
            guard requestPending else { return }
            await permission.request()
            requestPending = false
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { permission.refresh() }
        }
    }

    private func openSettings() {
        #if os(iOS) || os(visionOS)
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        #elseif os(macOS)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") { openURL(url) }
        #endif
    }
}
