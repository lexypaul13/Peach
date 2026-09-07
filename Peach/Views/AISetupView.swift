import SwiftUI

struct AISetupView: View {
    @Bindable var installer: AIModelInstaller

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(installer.status).font(.meetingDisplay(20, relativeTo: .title3))
            SectionNote("Models download during setup. Your recordings are processed on this device.")
            assetRow(title: "English speech", detail: "MANAGED BY APPLE", ready: installer.ready.contains("speech"))
            if let progress = installer.speechProgress {
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                    ProgressView(value: progress.fractionCompleted).tint(MeetingPalette.darkBrown)
                }
            }
            ForEach(installer.manifests) { manifest in
                VStack(alignment: .leading, spacing: 8) {
                    assetRow(
                        title: manifest.id == "qwen" ? "Meeting AI · Qwen 1.7B" : "Speaker detection",
                        detail: ByteCountFormatter.string(fromByteCount: manifest.bytes, countStyle: .file),
                        ready: installer.ready.contains(manifest.id)
                    )
                    if let progress = installer.progress[manifest.id], !installer.ready.contains(manifest.id) {
                        ProgressView(value: progress).tint(MeetingPalette.darkBrown)
                    }
                }
            }
            Toggle("Allow cellular model downloads", isOn: $installer.allowCellular)
                .font(.meetingDisplay(17, relativeTo: .body))
                .tint(MeetingPalette.darkBrown)
                .disabled(installer.busy)
            SectionNote("This setting controls Peach’s downloads. Apple manages speech downloads separately.")
            if installer.busy {
                GlassLabeledIconButton(title: "Cancel setup", systemImage: "xmark") { installer.cancel() }
            } else if !installer.allReady {
                GlassLabeledIconButton(title: "Prepare offline AI", systemImage: "arrow.down.circle") { installer.install() }
            }
            if let error = installer.error {
                Text(error)
                    .font(.meetingDisplay(15, relativeTo: .subheadline))
                    .foregroundStyle(MeetingPalette.darkBrown)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task { await installer.check() }
    }

    private func assetRow(title: String, detail: String, ready: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: ready ? "checkmark.circle.fill" : "circle")
                .font(.footnote)
                .foregroundStyle(ready ? MeetingPalette.darkBrown : Color.secondary)
                .accessibilityHidden(true)
            Text(title).font(.meetingDisplay(17, relativeTo: .body))
            Spacer(minLength: 8)
            Text(detail).font(.meetingLabel(11)).tracking(0.8).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(detail), \(ready ? "installed" : "not installed")")
    }
}
