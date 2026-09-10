import SwiftUI
import Observation

struct InteractiveMeetingDetailScreen: View {
    @Environment(\.dismiss) private var dismiss
    @State private var renameText = ""
    @State private var renameError: String?
    @State private var showFullTranscript = false
    @State private var showFullSummary = false
    @State private var showRename = false
    @State private var showMove = false
    @State private var showDelete = false
    @State private var showAttachments = false
    @State private var showReplaceDraft = false
    @State private var editingSection: EditableMeetingSection?

    let meeting: Meeting
    let processingPhase: MeetingProcessingPhase?
    let folders: [MeetingFolder]
    let isPinned: Bool
    let togglePin: () -> Void
    let rename: (String) -> String?
    let move: (UUID) -> Void
    let addAttachment: () -> Void
    let delete: () -> Void
    var files: LocalFileStore? = nil
    var recordingInProgress = false
    var saveSection: (MeetingSectionEdit) -> String? = { _ in nil }
    var aiCoordinator: MeetingAICoordinator? = nil
    var acceptDraft: () -> Void = {}
    var askMeeting: () -> Void = {}
    var openAISetup: () -> Void = {}
    var importFile: (URL) async -> String? = { _ in "Unavailable in preview." }
    var removeAttachment: (UUID) -> Void = { _ in }
    var closeRecordingDetail: (() -> Void)? = nil

    var body: some View {
        MeetingCanvas(background: MeetingPalette.beige) {
            VStack(alignment: .leading, spacing: 28) {
                ScreenIconBar(leadingSymbol: "chevron.left", leadingLabel: "Back", leadingAction: {
                    if let closeRecordingDetail { closeRecordingDetail() } else { dismiss() }
                }) {
                    detailMenu
                }
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(meeting.date) · \(meeting.duration)").font(.meetingLabel()).tracking(1.2)
                        Text(meeting.title).font(.meetingDisplay(39)).fontWeight(.medium).tracking(-1)
                        Button("Rename", systemImage: "pencil") {
                            renameText = meeting.title; renameError = nil; showRename = true
                        }.font(.caption)
                    }
                    Spacer(minLength: 12)
                }
                if meeting.date == "JUST NOW" { statusLabel("NEWLY COMPLETED · SAVED TO RECENT") }
                if isPinned { statusLabel("PINNED · SHOWN ON HOME") }
                if let processingPhase {
                    MockProcessingBanner(phase: processingPhase)
                }
                if meeting.ai != nil, !meeting.audioFileNames.isEmpty {
                    MeetingAIStatusView(meeting: meeting, coordinator: aiCoordinator, openSetup: openAISetup) { showReplaceDraft = true }
                }
                if meeting.ai == nil && !meeting.audioFileNames.isEmpty {
                    Button("Process recording", systemImage: "sparkles") {
                        if aiCoordinator?.installer.allReady == true { aiCoordinator?.retry(meeting.id) }
                        else { openAISetup() }
                    }
                }
                Button("Ask about this meeting", systemImage: "sparkles", action: askMeeting)
                RecordingPlaybackView(meeting: meeting, files: files, recordingInProgress: recordingInProgress)
                RuleSectionHeader(index: "01", title: "Summary")
                editButton(.summary)
                if processingPhase?.revealsSummary ?? true {
                    Text(meeting.summary.isEmpty ? "No summary yet. You can write one or finish AI setup." : meeting.summary)
                        .font(.meetingDisplay(24, relativeTo: .title2))
                        .lineSpacing(5)
                        .lineLimit(4)
                    if !meeting.summary.isEmpty {
                        Button("View full summary", systemImage: "doc.text") { showFullSummary = true }
                    }
                } else {
                    MockProcessingPlaceholder(label: "Summary appears after the transcript")
                }
                RuleSectionHeader(
                    index: "02",
                    title: "Transcript",
                    detail: (processingPhase?.revealsTranscript ?? true) ? "SAVED" : "TRANSCRIBING"
                )
                editButton(.transcript)
                if processingPhase?.revealsTranscript ?? true {
                    if meeting.transcript.isEmpty { Text("No transcript yet. Finish AI setup to process this recording.").foregroundStyle(.secondary) }
                    ForEach(meeting.transcript.prefix(3)) { TranscriptRow(segment: $0, textLineLimit: 3) }
                    if !meeting.transcript.isEmpty {
                        Button("View full transcript", systemImage: "text.alignleft") { showFullTranscript = true }
                    }
                } else {
                    MockProcessingPlaceholder(label: "Building the local transcript")
                }
                RuleSectionHeader(index: "03", title: "Attachments", detail: "\(meeting.attachments.count)")
                Button("Add attachment", systemImage: "paperclip") { showAttachments = true }
                if meeting.attachments.isEmpty {
                    Text("No attachments. Add a photo or file from the ••• menu.")
                        .font(.meetingDisplay(17, relativeTo: .body)).foregroundStyle(.secondary)
                } else {
                    MeetingAttachmentList(attachments: meeting.attachments, files: files, remove: removeAttachment)
                }
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showFullSummary) {
            MeetingFullSummaryView(meeting: meeting, save: saveSection, canEdit: processingPhase == nil)
        }
        .navigationDestination(isPresented: $showFullTranscript) {
            MeetingFullTranscriptView(meeting: meeting, save: saveSection)
        }
        .sheet(isPresented: $showReplaceDraft) {
            if let result = meeting.ai?.pendingResult { AIDraftReviewView(result: result, replace: acceptDraft) }
        }
        .sheet(item: $editingSection) { section in
            MeetingSectionEditor(section: section, meeting: meeting, save: saveSection)
        }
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
        .sheet(isPresented: $showAttachments) {
            LocalAttachmentPicker(importFile: importFile)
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

    private func editButton(_ section: EditableMeetingSection) -> some View {
        Button("Edit \(section.rawValue.lowercased())", systemImage: "square.and.pencil") {
            editingSection = section
        }
        .disabled(processingPhase != nil)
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
            Button("Add Attachment", systemImage: "paperclip") { showAttachments = true }
            ShareLink(item: meeting.exportText) { Label("Share meeting text", systemImage: "square.and.arrow.up") }
            if let files {
                ForEach(meeting.audioFileNames, id: \.self) { name in
                    if let url = try? files.existingURL(for: name) {
                        ShareLink(item: url) { Label("Share audio segment \((meeting.audioFileNames.firstIndex(of: name) ?? 0) + 1)", systemImage: "waveform") }
                    }
                }
                ForEach(meeting.attachments) { attachment in
                    if let name = attachment.fileName, let url = try? files.existingURL(for: name) {
                        ShareLink(item: url) { Label("Share \(attachment.name)", systemImage: "paperclip") }
                    }
                }
            }
            Divider()
            MeetingDeleteButton { showDelete = true }
        } label: {
            Image(systemName: "ellipsis").font(.title3.weight(.semibold)).frame(width: 40, height: 40)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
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
