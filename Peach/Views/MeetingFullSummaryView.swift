import SwiftUI

struct MeetingFullSummaryView: View {
    @Environment(\.dismiss) private var dismiss
    let meeting: Meeting
    let save: (MeetingSectionEdit) -> String?
    var canEdit = true
    @State private var editing = false

    private var paragraphs: [String] {
        meeting.summary.components(separatedBy: "\n\n")
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScreenIconBar(leadingAction: { dismiss() }) {
                Menu {
                    Button("Edit summary", systemImage: "square.and.pencil") { editing = true }
                        .disabled(!canEdit)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.title3.weight(.semibold))
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel("Summary actions")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    Text("Summary").font(.meetingDisplay(39)).fontWeight(.medium).tracking(-1.2)
                    Text(meeting.title).font(.headline)
                    if paragraphs.isEmpty {
                        Text("No summary yet.").foregroundStyle(.secondary)
                    }
                    ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                        Text(paragraph)
                            .font(.meetingDisplay(20, relativeTo: .body))
                            .lineSpacing(6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }
                .padding(20)
            }
            .accessibilityIdentifier("full-summary-scroll")
        }
        .background(MeetingPalette.beige)
        .foregroundStyle(MeetingPalette.black)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $editing) {
            MeetingSectionEditor(section: .summary, meeting: meeting, save: save)
        }
    }
}
