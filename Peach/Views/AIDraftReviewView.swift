import SwiftUI

struct AIDraftReviewView: View {
    let result: AIGeneratedResult
    let replace: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirm = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Your current edits are kept until you choose Replace.").font(.callout)
                    Text("Summary").font(.headline)
                    Text(result.summary)
                    Text("Decisions").font(.headline)
                    ForEach(result.decisions) { Text($0.text) }
                    Text("Action items").font(.headline)
                    ForEach(result.actions) { item in
                        VStack(alignment: .leading) {
                            Text(item.title)
                            if !item.owner.isEmpty { Text(item.owner).font(.caption) }
                        }
                    }
                }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(MeetingPalette.beige)
            .navigationTitle("New AI draft")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Keep my edits") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Replace") { confirm = true } }
            }
            .confirmationDialog("Replace your summary, decisions, and action items?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Replace with this draft", role: .destructive) { replace(); dismiss() }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}
struct MeetingSpeakerEditor: View {
    let transcript: [TranscriptSegment]
    let save: (MeetingSectionEdit) -> String?
    @Environment(\.dismiss) private var dismiss
    @State private var selected = ""
    @State private var name = ""
    @State private var error: String?
    var speakers: [String] { Array(Set(transcript.map(\.speaker))).sorted() }
    var body: some View {
        NavigationStack {
            Form {
                Picker("Speaker", selection: $selected) { ForEach(speakers, id: \.self) { Text($0).tag($0) } }
                TextField("New name", text: $name)
                if let error { Text(error) }
            }
            .scrollContentBackground(.hidden).background(MeetingPalette.beige)
            .navigationTitle("Rename speaker")
            .onAppear { selected = speakers.first ?? "" }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        error = save(.transcript(transcript.map { original in
                            var segment = original
                            if segment.speaker == selected { segment.speaker = name.trimmingCharacters(in: .whitespacesAndNewlines) }
                            return segment
                        }))
                        if error == nil { dismiss() }
                    }.disabled(selected.isEmpty || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }.interactiveDismissDisabled()
    }
}
