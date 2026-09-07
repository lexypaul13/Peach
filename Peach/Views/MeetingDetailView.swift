import SwiftUI
import Observation

struct InteractiveMeetingDetailScreen: View {
    @State private var renameText = ""
    @State private var renameError: String?
    @State private var showFullTranscript = false
    @State private var showRename = false
    @State private var showMove = false
    @State private var showDelete = false
    @State private var showAttachments = false
    @State private var sourcePassage: TranscriptSegment?
    @State private var showReplaceDraft = false
    @State private var editingSection: EditableMeetingSection?
    @State private var showNotes = false
    @State private var notesDraft = ""
    @State private var notesError: String?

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
    var saveNotes: (String) -> String? = { _ in nil }
    var saveSection: (MeetingSectionEdit) -> String? = { _ in nil }
    var aiCoordinator: MeetingAICoordinator? = nil
    var acceptDraft: () -> Void = {}
    var askMeeting: () -> Void = {}
    var toggleAction: (UUID) -> Void = { _ in }
    var importFile: (URL) async -> String? = { _ in "Unavailable in preview." }
    var removeAttachment: (UUID) -> Void = { _ in }

    var body: some View {
        MeetingCanvas(background: MeetingPalette.beige) {
            VStack(alignment: .leading, spacing: 28) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(meeting.date) · \(meeting.duration)").font(.meetingLabel()).tracking(1.2)
                        Text(meeting.title).font(.meetingDisplay(39)).fontWeight(.medium).tracking(-1)
                        Button("Rename", systemImage: "pencil") {
                            renameText = meeting.title; renameError = nil; showRename = true
                        }.font(.caption)
                    }
                    Spacer(minLength: 12)
                    detailMenu
                }
                if meeting.date == "JUST NOW" { statusLabel("NEWLY COMPLETED · SAVED TO RECENT") }
                if isPinned { statusLabel("PINNED · SHOWN ON HOME") }
                if let processingPhase {
                    MockProcessingBanner(phase: processingPhase)
                }
                if meeting.ai != nil, !meeting.audioFileNames.isEmpty {
                    MeetingAIStatusView(meeting: meeting, coordinator: aiCoordinator) { showReplaceDraft = true }
                }
                if meeting.ai == nil && !meeting.audioFileNames.isEmpty {
                    Button("Process recording", systemImage: "sparkles") { aiCoordinator?.retry(meeting.id) }
                }
                Button("Ask about this meeting", systemImage: "sparkles", action: askMeeting)
                RecordingPlaybackView(meeting: meeting, files: files, recordingInProgress: recordingInProgress)
                RuleSectionHeader(index: "01", title: "Summary")
                editButton(.summary)
                if processingPhase?.revealsSummary ?? true {
                    Text(meeting.summary.isEmpty ? "No summary yet. You can write one or prepare offline AI in Settings." : meeting.summary).font(.meetingDisplay(24, relativeTo: .title2)).lineSpacing(5)
                } else {
                    MockProcessingPlaceholder(label: "Summary appears after the transcript")
                }
                RuleSectionHeader(
                    index: "02",
                    title: "Action items",
                    detail: (processingPhase?.revealsActions ?? true) ? "\(meeting.actionItems.count)" : "PROCESSING"
                )
                editButton(.actions)
                if processingPhase?.revealsActions ?? true {
                    if meeting.actionItems.isEmpty { Text("No action items yet.").foregroundStyle(.secondary) }
                    ForEach(meeting.actionItems) { item in
                        Button { toggleAction(item.id) } label: { ActionItemRow(item: item, accent: MeetingPalette.darkBrown) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(item.isComplete ? "Mark incomplete" : "Complete"): \(item.title)")
                        sourceButtons(item.sourceIDs ?? [])
                    }
                } else {
                    MockProcessingPlaceholder(label: "Listening for concrete next steps")
                }
                RuleSectionHeader(index: "03", title: "Decisions")
                editButton(.decisions)
                ForEach(meeting.ai?.decisions ?? []) { decision in
                    Text(decision.text)
                    sourceButtons(decision.sourceIDs)
                }
                RuleSectionHeader(index: "04", title: "Personal notes")
                Text(meeting.personalNotes.isEmpty ? "No notes yet." : meeting.personalNotes).font(.meetingDisplay(18, relativeTo: .body))
                    .padding(18)
                Button("Edit notes", systemImage: "square.and.pencil") {
                    notesDraft = meeting.personalNotes; notesError = nil; showNotes = true
                }
                RuleSectionHeader(
                    index: "05",
                    title: "Transcript",
                    detail: (processingPhase?.revealsTranscript ?? true) ? "SAVED" : "TRANSCRIBING"
                )
                editButton(.transcript)
                if processingPhase?.revealsTranscript ?? true {
                    if meeting.transcript.isEmpty { Text("No transcript yet. Prepare offline AI in Settings to process this recording.").foregroundStyle(.secondary) }
                    ForEach(meeting.transcript.prefix(3)) { TranscriptRow(segment: $0, textLineLimit: 3) }
                    if !meeting.transcript.isEmpty {
                        Button("View full transcript", systemImage: "text.alignleft") { showFullTranscript = true }
                    }
                } else {
                    MockProcessingPlaceholder(label: "Building the local transcript")
                }
                RuleSectionHeader(index: "06", title: "Attachments", detail: "\(meeting.attachments.count)")
                Button("Add attachment", systemImage: "paperclip") { showAttachments = true }
                if meeting.attachments.isEmpty {
                    Text("No attachments. Add a photo or file from the ••• menu.")
                        .font(.meetingDisplay(17, relativeTo: .body)).foregroundStyle(.secondary)
                } else {
                    MeetingAttachmentList(attachments: meeting.attachments, files: files, remove: removeAttachment)
                }
            }
        }
        .navigationTitle("Meeting Detail")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showFullTranscript) {
            MeetingFullTranscriptView(meeting: meeting, save: saveSection)
        }
        .sheet(item: $sourcePassage) { passage in
            NavigationStack {
                ScrollView { TranscriptRow(segment: passage).padding(20) }
                    .background(MeetingPalette.beige).navigationTitle("Source passage")
                    .toolbar { Button("Done") { sourcePassage = nil } }
            }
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
        .sheet(isPresented: $showNotes) {
            NavigationStack {
                VStack(alignment: .leading, spacing: 12) {
                    TextEditor(text: $notesDraft)
                        .scrollContentBackground(.hidden)
                        .accessibilityLabel("Meeting notes")
                    if let notesError { Text(notesError).foregroundStyle(MeetingPalette.darkBrown) }
                }
                .padding(20)
                .background(MeetingPalette.beige)
                .navigationTitle("Notes")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        notesError = saveNotes(notesDraft)
                        if notesError == nil { showNotes = false }
                    }
                } }
                .task(id: notesDraft) {
                    do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                    notesError = saveNotes(notesDraft)
                }
            }
            .interactiveDismissDisabled(notesError != nil || notesDraft != meeting.personalNotes)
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

    private func sourceButtons(_ ids: [UUID]) -> some View {
        ForEach(ids, id: \.self) { id in
            if let passage = meeting.transcript.first(where: { $0.id == id }) {
                Button("Source · \(passage.timestamp)", systemImage: "text.quote") { sourcePassage = passage }
                    .font(.caption)
            }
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
