import SwiftUI

struct ConversationExportView: View {
    let snapshot: ConversationExportSnapshot
    var exporter: any ConversationExporting = LocalConversationExporter()
    @Environment(\.dismiss) private var dismiss
    @State private var format: ConversationExportFormat = .pdf
    @State private var preparedFormat: ConversationExportFormat?
    @State private var file: URL?
    @State private var error: String?
    @State private var retryCount = 0

    var body: some View {
        NavigationStack {
            ScrollView {
              VStack(alignment: .leading, spacing: 24) {
                Text(snapshot.title).font(.meetingDisplay(26, relativeTo: .title2)).fontWeight(.medium)
                Text("Questions, answers, and cited excerpts.").font(.subheadline).foregroundStyle(.secondary)
                Picker("Format", selection: $format) {
                    ForEach(ConversationExportFormat.allCases) { format in Text(format.title).tag(format) }
                }.pickerStyle(.segmented)
                if let file, preparedFormat == format {
                    ShareLink(item: file) { Label("Share or save", systemImage: "square.and.arrow.up") }
                        .font(.headline).frame(minHeight: 44)
                        .accessibilityIdentifier("chat-export-share")
                } else if let error {
                    Text(error).font(.callout)
                    Button("Retry export", systemImage: "arrow.clockwise") { retryCount += 1 }
                        .frame(minHeight: 44)
                } else {
                    ProgressView("Preparing \(format.title)…")
                }
              }
              .padding(24)
              .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(MeetingPalette.beige)
            .foregroundStyle(MeetingPalette.black)
            .navigationTitle("Export conversation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task(id: format.rawValue + "-\(retryCount)") { await prepare() }
        }
        .tint(MeetingPalette.darkBrown)
        .presentationDetents([.medium, .large])
    }

    private func prepare() async {
        file = nil; error = nil; preparedFormat = nil
        let selected = format
        do {
            let url = try await exporter.export(snapshot, format: selected)
            try Task.checkCancellation()
            file = url; preparedFormat = selected
        } catch is CancellationError { }
        catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}
