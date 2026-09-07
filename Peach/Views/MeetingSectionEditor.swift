import SwiftUI

enum EditableMeetingSection: String, Identifiable {
    case summary = "Summary", actions = "Action items", transcript = "Transcript", decisions = "Decisions"
    var id: String { rawValue }
}

struct MeetingSectionEditor: View {
    @Environment(\.dismiss) private var dismiss
    let section: EditableMeetingSection
    let save: (MeetingSectionEdit) -> String?
    @State private var summary: String
    @State private var actions: [MeetingActionItem]
    @State private var transcript: [TranscriptSegment]
    @State private var decisions: [MeetingDecision]
    @State private var error: String?

    init(section: EditableMeetingSection, meeting: Meeting, save: @escaping (MeetingSectionEdit) -> String?) {
        self.section = section
        self.save = save
        _decisions = State(initialValue: meeting.ai?.decisions ?? [])
        _summary = State(initialValue: meeting.summary)
        _actions = State(initialValue: meeting.actionItems)
        _transcript = State(initialValue: meeting.transcript)
    }

    var body: some View {
        NavigationStack {
            Form {
                switch section {
                case .decisions:
                    ForEach($decisions) { $decision in
                        TextField("Decision", text: $decision.text, axis: .vertical)
                        Button("Remove decision", role: .destructive) { decisions.removeAll { $0.id == decision.id } }
                    }
                    Button("Add decision", systemImage: "plus") { decisions.append(.init(text: "")) }
                case .summary:
                    TextEditor(text: $summary)
                        .frame(minHeight: 260)
                        .scrollContentBackground(.hidden)
                        .accessibilityLabel("Summary")
                        .listRowBackground(Color.clear)
                case .actions:
                    ForEach($actions) { $item in
                        Section {
                            TextField("Task", text: $item.title, axis: .vertical)
                            TextField("Owner (optional)", text: $item.owner)
                            TextField("Deadline (optional)", text: Binding(get: { item.deadline ?? "" }, set: { item.deadline = $0.isEmpty ? nil : $0 }))
                            Toggle("Completed", isOn: $item.isComplete)
                            Button("Remove task", role: .destructive) { actions.removeAll { $0.id == item.id } }
                        }
                    }
                    Button("Add task", systemImage: "plus") {
                        actions.append(.init(title: "", owner: "", isComplete: false))
                    }
                case .transcript:
                    ForEach($transcript) { $segment in
                        Section {
                            TextField("Speaker", text: $segment.speaker)
                            TextField("Time (e.g. 00:30)", text: $segment.timestamp)
                            TextField("Words", text: $segment.text, axis: .vertical)
                                .lineLimit(3...12)
                            Button("Remove passage", role: .destructive) { transcript.removeAll { $0.id == segment.id } }
                        }
                    }
                    Button("Add passage", systemImage: "plus") {
                        transcript.append(.init(speaker: "Unknown speaker", timestamp: "", text: ""))
                    }
                }
                if let error { Text(error).foregroundStyle(MeetingPalette.darkBrown) }
            }
            .scrollContentBackground(.hidden)
            .background(MeetingPalette.beige)
            .navigationTitle("Edit \(section.rawValue.lowercased())")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let edit: MeetingSectionEdit
                        switch section {
                        case .decisions: edit = .decisions(decisions.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
                        case .summary: edit = .summary(summary)
                        case .actions:
                            guard actions.allSatisfy({ !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                                error = "Give each task a title or remove the empty task."; return
                            }
                            edit = .actions(actions)
                        case .transcript:
                            guard transcript.allSatisfy({ !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                                error = "Enter words for each passage or remove the empty passage."; return
                            }
                            edit = .transcript(transcript)
                        }
                        error = save(edit)
                        if error == nil { dismiss() }
                    }
                }
            }
        }
        .tint(MeetingPalette.darkBrown)
        .interactiveDismissDisabled()
    }
}
