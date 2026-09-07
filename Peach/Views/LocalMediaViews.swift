import SwiftUI
import QuickLook
import PhotosUI
import UniformTypeIdentifiers

struct RecordingPlaybackView: View {
    let meeting: Meeting
    let files: LocalFileStore?
    var recordingInProgress = false
    @State private var playback = AudioPlaybackViewModel()
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let error = playback.errorMessage {
                Text(error).foregroundStyle(MeetingPalette.darkBrown)
            } else if meeting.audioFileNames.isEmpty {
                Text("No audio recording is attached to this meeting.").foregroundStyle(.secondary)
            } else {
                TimelineView(.periodic(from: .now, by: 0.3)) { _ in
                    HStack(spacing: 16) {
                        Button(playback.isPlaying ? "Pause playback" : "Play recording",
                               systemImage: playback.isPlaying ? "pause.fill" : "play.fill", action: playback.toggle)
                            .labelStyle(.iconOnly)
                            .frame(width: 48, height: 48)
                            .background(MeetingPalette.brown, in: Circle())
                            .disabled(recordingInProgress)
                        VStack(alignment: .leading) {
                            Slider(value: Binding(get: { playback.position }, set: { playback.seek(to: $0) }), in: 0...max(0.01, playback.duration))
                                .accessibilityLabel("Playback position")
                            Text("\(mockRecordingTime(playback.position)) / \(mockRecordingTime(playback.duration))")
                                .font(.caption.monospacedDigit())
                        }
                    }
                }
                if recordingInProgress { Text("Pause the current recording to play audio.").font(.caption) }
            }
        }
        .padding(18)
        .background(MeetingPalette.white, in: RoundedRectangle(cornerRadius: 22))
        .tint(MeetingPalette.darkBrown)
        .onAppear { playback.load(names: meeting.audioFileNames, files: files) }
        .onDisappear { playback.stop() }
    }
}

struct MeetingAttachmentList: View {
    let attachments: [MeetingAttachment]
    let files: LocalFileStore?
    let remove: (UUID) -> Void
    @State private var previewURL: URL?
    @State private var error: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(attachments) { attachment in
                HStack {
                    Button {
                        do {
                            guard let name = attachment.fileName, let files else { throw LocalStorageError.invalidFile }
                            previewURL = try files.existingURL(for: name)
                        } catch { self.error = error.localizedDescription }
                    } label: { Label(attachment.name, systemImage: "doc") }
                    Spacer()
                    Button("Remove attachment", systemImage: "xmark.circle") { remove(attachment.id) }
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
            if let error { Text(error).font(.caption).foregroundStyle(MeetingPalette.darkBrown) }
        }
        .quickLookPreview($previewURL)
    }
}

extension UTType {
    nonisolated static let peachBackup = UTType(exportedAs: "com.peach.library-backup", conformingTo: .package)
}
// The wrapper is private and never mutated after initialization. Export only reads it.
nonisolated struct PeachBackupDocument: FileDocument, @unchecked Sendable {
    static var readableContentTypes: [UTType] { [.peachBackup] }
    private let wrapper: FileWrapper
    init(url: URL) throws { wrapper = try FileWrapper(url: url, options: []) }
    init(configuration: ReadConfiguration) throws { wrapper = configuration.file }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { wrapper }
}

struct LocalAttachmentPicker: View {
    @Environment(\.dismiss) private var dismiss
    let importFile: (URL) async -> String?
    @State private var showFiles = false
    @State private var selection: PhotosPickerItem?
    @State private var isImporting = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 24) {
                Text("Add context to your meeting").font(.title2)
                PhotosPicker(selection: $selection, matching: .images) {
                    Label("Choose a photo", systemImage: "photo")
                }
                Button("Choose a file", systemImage: "doc") { showFiles = true }
                if isImporting { ProgressView("Copying attachment…") }
                if let error { Text(error).foregroundStyle(MeetingPalette.darkBrown) }
                Spacer()
            }
            .padding(24)
            .background(MeetingPalette.beige)
            .navigationTitle("Attachments")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() }.disabled(isImporting) } }
            .disabled(isImporting)
        }
        .tint(MeetingPalette.darkBrown)
        .interactiveDismissDisabled(isImporting)
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.item]) { result in
            Task {
                do {
                    let url = try result.get()
                    isImporting = true
                    defer { isImporting = false }
                    error = await importFile(url)
                    if error == nil { dismiss() }
                } catch { self.error = error.localizedDescription }
            }
        }
        .onChange(of: selection) {
            guard let selection else { return }
            Task {
                isImporting = true
                defer { isImporting = false; self.selection = nil }
                do {
                    guard let data = try await selection.loadTransferable(type: Data.self) else { throw LocalStorageError.invalidFile }
                    let ext = selection.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
                    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
                    try data.write(to: url, options: .atomic)
                    defer { try? FileManager.default.removeItem(at: url) }
                    error = await importFile(url)
                    if error == nil { dismiss() }
                } catch { self.error = error.localizedDescription }
            }
        }
    }
}
