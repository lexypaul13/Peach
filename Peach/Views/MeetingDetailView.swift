import SwiftUI
import Observation

struct InteractiveMeetingDetailScreen: View {
    @State private var renameText = ""
    @State private var renameError: String?
    @State private var showRename = false
    @State private var showMove = false
    @State private var showDelete = false
    @State private var exported = false

    let meeting: Meeting
    let processingPhase: MeetingProcessingPhase?
    let folders: [MeetingFolder]
    let isPinned: Bool
    let togglePin: () -> Void
    let rename: (String) -> String?
    let move: (UUID) -> Void
    let addAttachment: () -> Void
    let delete: () -> Void

    var body: some View {
        MeetingCanvas(background: MeetingPalette.beige) {
            VStack(alignment: .leading, spacing: 28) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(meeting.date) · \(meeting.duration)").font(.meetingLabel()).tracking(1.2)
                        Text(meeting.title).font(.meetingDisplay(39)).fontWeight(.medium).tracking(-1)
                    }
                    Spacer(minLength: 12)
                    detailMenu
                }
                if meeting.date == "JUST NOW" { statusLabel("NEWLY COMPLETED · SAVED TO RECENT") }
                if isPinned { statusLabel("PINNED · SHOWN ON HOME") }
                if exported { statusLabel("EXPORT PREPARED · MOCK ACTION") }
                if let processingPhase {
                    MockProcessingBanner(phase: processingPhase)
                }
                AudioPlayerPlaceholder()
                RuleSectionHeader(index: "01", title: "Summary")
                if processingPhase?.revealsSummary ?? true {
                    Text(meeting.summary).font(.meetingDisplay(24, relativeTo: .title2)).lineSpacing(5)
                } else {
                    MockProcessingPlaceholder(label: "Summary appears after the transcript")
                }
                RuleSectionHeader(
                    index: "02",
                    title: "Action items",
                    detail: (processingPhase?.revealsActions ?? true) ? "\(meeting.actionItems.count)" : "PROCESSING"
                )
                if processingPhase?.revealsActions ?? true {
                    ForEach(meeting.actionItems) { ActionItemRow(item: $0) }
                } else {
                    MockProcessingPlaceholder(label: "Listening for concrete next steps")
                }
                RuleSectionHeader(index: "03", title: "Personal notes")
                Text(meeting.personalNotes).font(.meetingDisplay(18, relativeTo: .body))
                    .padding(18).background(MeetingPalette.white, in: RoundedRectangle(cornerRadius: 22))
                RuleSectionHeader(
                    index: "04",
                    title: "Transcript",
                    detail: (processingPhase?.revealsTranscript ?? true) ? "SAVED" : "TRANSCRIBING"
                )
                if processingPhase?.revealsTranscript ?? true {
                    ForEach(meeting.transcript) { TranscriptRow(segment: $0) }
                } else {
                    MockProcessingPlaceholder(label: "Building the local transcript")
                }
                RuleSectionHeader(index: "05", title: "Attachments", detail: "\(meeting.attachments.count)")
                if meeting.attachments.isEmpty {
                    Text("No attachments. Add a mock photo from the ••• menu.")
                        .font(.meetingDisplay(17, relativeTo: .body)).foregroundStyle(.secondary)
                } else {
                    ScrollView(.horizontal) {
                        HStack { ForEach(meeting.attachments) { AttachmentThumbnail(attachment: $0) } }
                    }
                    .scrollIndicators(.hidden)
                }
            }
        }
        .navigationTitle("Meeting Detail")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showRename) {
            NavigationStack {
                VStack(alignment: .leading, spacing: 20) {
                    TextField("Meeting title", text: $renameText, axis: .vertical)
                        .font(.meetingDisplay(23, relativeTo: .title3))
                        .lineLimit(1...4)
                        .padding(18)
                        .background(MeetingPalette.white, in: RoundedRectangle(cornerRadius: 20))
                    if let renameError {
                        Label(renameError, systemImage: "exclamationmark.circle")
                            .foregroundStyle(MeetingPalette.darkBrown)
                    }
                    Spacer()
                }
                .padding(20)
                .background(MeetingPalette.beige)
                .navigationTitle("Rename meeting")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showRename = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            renameError = rename(renameText)
                            if renameError == nil { showRename = false }
                        }
                        .disabled(renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .tint(MeetingPalette.darkBrown)
            .presentationDetents([.medium, .large])
        }
        .confirmationDialog("Move to Folder", isPresented: $showMove, titleVisibility: .visible) {
            if folders.isEmpty { Text("Create a folder in the Folders tab first.") }
            ForEach(folders) { folder in Button(folder.name) { move(folder.id) } }
            Button("Cancel", role: .cancel) { }
        }
        .confirmationDialog("Move meeting to Recently Deleted?", isPresented: $showDelete, titleVisibility: .visible) {
            Button("Delete Meeting", role: .destructive, action: delete)
            Button("Cancel", role: .cancel) { }
        }
    }

    private func statusLabel(_ text: String) -> some View {
        Text(text).font(.meetingLabel(9)).fontWeight(.bold).tracking(1.2).foregroundStyle(MeetingPalette.darkBrown)
    }

    private var detailMenu: some View {
        Menu {
            Button("Rename", systemImage: "pencil") {
                renameText = meeting.title
                renameError = nil
                showRename = true
            }
            MeetingPinButton(isPinned: isPinned, action: togglePin)
            Button("Move to Folder", systemImage: "folder") { showMove = true }
            Button("Add Attachment", systemImage: "paperclip", action: addAttachment)
            Button("Share / Export", systemImage: "square.and.arrow.up") { exported = true }
            Divider()
            MeetingDeleteButton { showDelete = true }
        } label: {
            Image(systemName: "ellipsis").font(.title3).frame(width: 44, height: 44)
                .background(MeetingPalette.white, in: Circle())
        }
        .accessibilityLabel("Meeting actions")
        .foregroundStyle(MeetingPalette.black)
    }
}

#Preview("Meeting Detail Screen") {
    NavigationStack {
        InteractiveMeetingDetailScreen(
            meeting: MeetingMockData.recentMeetings[0],
            processingPhase: .summarizing,
            folders: MeetingMockData.folders,
            isPinned: false,
            togglePin: { },
            rename: { _ in nil },
            move: { _ in },
            addAttachment: { },
            delete: { }
        )
    }
}
