import SwiftUI

struct AISetupView: View {
    @Bindable var installer: AIModelInstaller
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(ByteCountFormatter.string(fromByteCount: installer.totalBytes, countStyle: .file) + " + English speech assets")
                .font(.meetingDisplay(20, relativeTo: .title3)).fontWeight(.medium)
            Text("Internet is needed for setup. Apple manages the speech download; its size varies.")
                .font(.callout).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                if installer.busy { ProgressView().tint(MeetingPalette.darkBrown) }
                else { Image(systemName: installer.canContinue ? "checkmark.circle.fill" : installer.phase == .failed || installer.phase == .unavailable ? "exclamationmark.circle" : "arrow.down.circle") }
                Text(installer.status).font(.headline)
            }.accessibilityIdentifier("setup-status")
            ForEach(["speech", "speakers", "qwen"], id: \.self) { id in
                componentRow(id)
            }
            if let reason = installer.unavailableReason {
                Text(reason).font(.callout).fixedSize(horizontal: false, vertical: true)
            } else {
                Toggle("Allow cellular downloads", isOn: $installer.allowCellular)
                    .font(.meetingDisplay(17, relativeTo: .body)).disabled(installer.busy)
                Text("Wi-Fi is preferred. This choice controls Peach’s downloads; Apple manages speech downloads separately.")
                    .font(.caption).foregroundStyle(.secondary)

            }
            if let error = installer.error {
                Text(error).font(.callout).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("setup-error")
            }
            if installer.phase == .paused || installer.phase == .failed {
                Text("Verified files are kept. An interrupted file may need to download again.").font(.caption)
            }
            if installer.unavailableReason == nil && !installer.canContinue {
                Text("Keep Peach open while setup runs. You can pause and return later.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .task { await installer.checkIfNeeded() }
    }
    private func componentRow(_ id: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: installer.ready.contains(id) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(MeetingPalette.darkBrown)
                VStack(alignment: .leading, spacing: 4) {
                    Text(AIModelInstaller.title(id)).font(.meetingDisplay(17, relativeTo: .body))
                    Text(installer.ready.contains(id) ? "Verified and ready" : installer.component == id ? installer.status : "Not installed")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if let manifest = installer.manifests.first(where: { $0.id == id }) {
                    Text(ByteCountFormatter.string(fromByteCount: manifest.bytes, countStyle: .file)).font(.caption)
                }
            }.accessibilityElement(children: .combine)
        }.padding(.vertical, 6)
    }
}
