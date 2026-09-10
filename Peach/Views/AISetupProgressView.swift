import SwiftUI

/// Kept above the download controls so progress remains visible while content scrolls.
struct AISetupProgressView: View {
    @Bindable var installer: AIModelInstaller
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TimelineView(.animation(minimumInterval: 1,
                                paused: !installer.busy || scenePhase != .active)) { context in
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(installer.status).font(.subheadline.weight(.medium))
                    Spacer(minLength: 8)
                    if let fraction {
                        Text(fraction, format: .percent.precision(.fractionLength(0)))
                            .font(.caption).monospacedDigit()
                    }
                }
                if let fraction {
                    ProgressView(value: fraction).tint(MeetingPalette.darkBrown)
                        .accessibilityLabel(installer.status)
                } else if installer.busy {
                    ProgressView().progressViewStyle(.linear).tint(MeetingPalette.darkBrown)
                        .accessibilityLabel(installer.status)
                }
                if let start = installer.downloadStartedAt {
                    let elapsed = max(0, (installer.downloadFinishedAt ?? context.date).timeIntervalSince(start))
                    Text("\(duration(elapsed)) elapsed").font(.caption).monospacedDigit()
                }
                if installer.phase == .downloading, let remaining = installer.downloadEstimate.remaining(at: ProcessInfo.processInfo.systemUptime) {
                    Text("About \(duration(remaining)) left for this download · verification follows")
                        .font(.caption).foregroundStyle(.secondary)
                } else if installer.phase == .downloading {
                    Text(installer.component == "speech" ? "Time remaining isn’t available for English speech." : "Estimating download time…")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("setup-download-progress")
        }
    }

    private var fraction: Double? {
        if installer.canContinue { return 1 }
        guard installer.phase == .downloading, let component = installer.component else { return nil }
        if component == "speech", let progress = installer.speechProgress, progress.totalUnitCount > 0 {
            return min(1, max(0, progress.fractionCompleted))
        }
        return installer.progress[component]
    }

    private func duration(_ seconds: TimeInterval) -> String {
        let seconds = Int(min(359_999, max(0, seconds)).rounded(.up))
        if seconds < 60 { return "\(seconds)s" }
        return "\(seconds / 60)m \(seconds % 60)s"
    }
}
