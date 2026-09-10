import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#endif

struct LocalSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    let viewModel: PeachAppViewModel
    @State private var bytes: Int64 = 0
    @State private var error: String?
    @State private var busy = false
    @State private var exportDocument: PeachBackupDocument?
    @State private var exportURL: URL?
    @State private var showExport = false
    @State private var showImport = false
    @State private var confirmImport = false
    @State private var showIntroduction = false

    private var backupBlocked: Bool { busy || viewModel.activeRecording != nil }

    var body: some View {
        MeetingCanvas(background: MeetingPalette.beige) {
            VStack(alignment: .leading, spacing: 30) {
                VStack(alignment: .leading, spacing: 18) {
                    ScreenIconBar(leadingSymbol: "chevron.left") { dismiss() }
                    Text("Settings").font(.meetingDisplay(45)).fontWeight(.medium).tracking(-1.5)
                }
                section("01", "On this device") {
                    SectionNote("Peach keeps recordings, attachments, and meeting information on this device. No server or cloud sync is used.")
                    valueRow("Audio and attachments", ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))
                    SectionNote("Uninstalling Peach removes its local library. Export a backup to keep a separate copy.")
                }
                section("02", "Backup and restore", detail: backupBlocked ? "UNAVAILABLE" : nil) {
                    VStack(alignment: .leading, spacing: 14) {
                        GlassLabeledIconButton(title: "Export library backup", systemImage: "square.and.arrow.up", action: exportBackup)
                        GlassLabeledIconButton(title: "Restore a backup", systemImage: "arrow.counterclockwise") { confirmImport = true }
                    }
                    .disabled(backupBlocked)
                    if viewModel.activeRecording != nil {
                        SectionNote("Finish or discard the current recording before exporting or restoring a backup.")
                    }
                }
                section("03", "Microphone") {
                    SectionNote("Microphone access is requested when you start recording. You can change access in system Settings.")
                    #if os(iOS)
                    GlassLabeledIconButton(title: "Open Settings", systemImage: "gear") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    #endif
                }
                section("04", "About") {
                    GlassLabeledIconButton(title: "About Peach", systemImage: "sparkles") { showIntroduction = true }
                }
                if busy {
                    HStack(spacing: 10) {
                        ProgressView().tint(MeetingPalette.darkBrown)
                        Text("Preparing your library…").font(.meetingDisplay(15, relativeTo: .subheadline))
                    }
                }
                if let error {
                    Text(error)
                        .font(.meetingDisplay(15, relativeTo: .subheadline))
                        .foregroundStyle(MeetingPalette.darkBrown)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .sheet(isPresented: $showIntroduction) { AboutPeachView() }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            if let files = viewModel.localFiles {
                do { bytes = try await LocalFileOperations.storageBytes(files: files) }
                catch { self.error = error.localizedDescription }
            }
        }
        .confirmationDialog("Replace this library with a backup?", isPresented: $confirmImport, titleVisibility: .visible) {
            Button("Choose backup", role: .destructive) { showImport = true }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Restoring replaces the current meetings and folders. Export a backup of this library first if you want to keep it.")
        }
        .fileImporter(isPresented: $showImport, allowedContentTypes: [.peachBackup, .folder]) { result in
            Task {
                busy = true; error = nil
                defer { busy = false }
                do { try await viewModel.restoreBackup(result.get()) }
                catch { self.error = error.localizedDescription }
            }
        }
        .fileExporter(isPresented: $showExport, document: exportDocument, contentType: .peachBackup, defaultFilename: "Peach backup") { result in
            if case .failure(let failure) = result { error = failure.localizedDescription }
            if let exportURL { try? FileManager.default.removeItem(at: exportURL.deletingLastPathComponent()) }
            exportDocument = nil
            exportURL = nil
        }
    }

    @ViewBuilder
    private func section<Content: View>(_ index: String, _ title: String, detail: String? = nil,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            RuleSectionHeader(index: index, title: title, detail: detail)
            content()
        }
    }

    private func valueRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label).font(.meetingDisplay(17, relativeTo: .body))
            Spacer(minLength: 8)
            Text(value).font(.meetingLabel(13)).monospacedDigit().foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func exportBackup() {
        Task {
            busy = true; error = nil
            defer { busy = false }
            do {
                let url = try await viewModel.exportBackup()
                exportURL = url
                exportDocument = try PeachBackupDocument(url: url)
                showExport = true
            } catch { self.error = error.localizedDescription }
        }
    }
}
