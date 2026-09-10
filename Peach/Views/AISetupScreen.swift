import SwiftUI

struct AISetupScreen: View {
    let installer: AIModelInstaller?
    var initializationError: String?
    var retryInitialization: () -> Void = {}
    let complete: () -> Void
    var back: (() -> Void)?
    var close: (() -> Void)?
    var microphoneService: any MicrophonePermissionServing = LiveMicrophonePermission()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if let back { GlassIconButton(title: "Back", systemImage: "chevron.left", action: back) }
                Spacer()
                if let close { GlassIconButton(title: "Close setup", systemImage: "xmark", action: close) }
            }.padding(.horizontal, 20).frame(minHeight: 52)
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("ON YOUR DEVICE").font(.meetingLabel()).tracking(2)
                    Text("Prepare your offline AI").font(.meetingDisplay(40)).fontWeight(.medium).tracking(-1.2)
                        .accessibilityAddTraits(.isHeader)
                    Text("Download the tools Peach needs to transcribe, summarize, and answer questions about your meetings. After setup, processing happens on your device.")
                        .font(.meetingDisplay(18, relativeTo: .body)).lineSpacing(3)
                    OnboardingMicrophoneView(service: microphoneService)
                    if let installer { AISetupView(installer: installer) }
                    else {
                        Text(initializationError ?? "AI setup couldn’t open. Your library has been kept.")
                        Button("Retry setup", systemImage: "arrow.clockwise", action: retryInitialization)
                    }
                }.padding(24).frame(maxWidth: 580).frame(maxWidth: .infinity)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 12) {
                if let installer, installer.downloadStartedAt != nil {
                    AISetupProgressView(installer: installer)
                }
                if let installer, installer.unavailableReason == nil, !installer.canContinue {
                    if installer.busy && installer.phase != .checking {
                        Button("Pause download", systemImage: "pause.fill") { installer.cancel() }
                            .disabled(installer.phase == .pausing).frame(minHeight: 44)
                    } else {
                        OnboardingPrimaryButton(title: installer.phase == .paused ? "Resume download" : installer.phase == .failed ? "Retry download" : "Download AI",
                            disabled: !installer.canInstall, action: installer.install)
                            .accessibilityIdentifier("setup-download")
                    }
                }
                OnboardingPrimaryButton(title: "Start using Peach", disabled: installer?.canContinue != true, action: complete)
                    .accessibilityIdentifier("setup-continue")
            }.padding(24).background(MeetingPalette.beige)
        }
        .background(MeetingPalette.beige).foregroundStyle(MeetingPalette.black).tint(MeetingPalette.darkBrown)
        .interactiveDismissDisabled(close == nil)
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { installer?.pauseForBackground() }
        }
        .onDisappear { installer?.cancel() }
    }
}
