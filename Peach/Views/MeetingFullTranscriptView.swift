import SwiftUI

struct MeetingFullTranscriptView: View {
    @Environment(\.dismiss) private var dismiss
    let meeting: Meeting
    let save: (MeetingSectionEdit) -> String?
    @State private var editing = false
    @State private var renamingSpeaker = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ScreenIconBar(leadingAction: { dismiss() }) {
                    Menu {
                        Button("Edit transcript", systemImage: "square.and.pencil") { editing = true }
                        Button("Rename speaker", systemImage: "person") { renamingSpeaker = true }
                            .disabled(meeting.transcript.isEmpty)
                    } label: {
                        Image(systemName: "ellipsis").font(.title3).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Transcript actions")
                }
                Text("Transcript").font(.meetingDisplay(39)).fontWeight(.medium).tracking(-1.2)
                Text(meeting.title).font(.headline)
                if meeting.transcript.isEmpty { Text("No transcript yet.") }
                ForEach(meeting.transcript) { TranscriptRow(segment: $0) }
            }
            .padding(20)
        }
        .background(MeetingPalette.beige)
        .foregroundStyle(MeetingPalette.black)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $editing) { MeetingSectionEditor(section: .transcript, meeting: meeting, save: save) }
        .sheet(isPresented: $renamingSpeaker) { MeetingSpeakerEditor(transcript: meeting.transcript, save: save) }
    }
}
