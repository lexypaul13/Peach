import SwiftUI
import Observation

struct InteractiveFolderLibraryScreen: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var openingFolderID: UUID?
    @State private var query = ""
    @State private var showCreate = false
    @State private var renameTarget: MeetingFolder?

    let folders: [MeetingFolder]
    var folderMeetingCounts: [UUID: Int] = [:]
    let create: (String, String) -> String?
    let rename: (UUID, String) -> String?
    let delete: (UUID) -> Void
    let open: (UUID) -> Void
    var isActive = true

    private var results: [MeetingFolder] {
        guard !query.isEmpty else { return folders }
        return folders.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .bottom, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("LIBRARY · \(folders.count) FOLDERS")
                        .font(.meetingLabel())
                        .tracking(1.4)
                    Text("Folders")
                        .font(.meetingDisplay(44))
                        .fontWeight(.medium)
                        .tracking(-1.2)
                }
                Spacer(minLength: 0)
                GlassIconButton(title: "Create folder", systemImage: "folder.badge.plus", size: 52) {
                    showCreate = true
                }
                .sheet(isPresented: $showCreate) {
                    InteractiveCreateFolderSheet(create: create)
                        .presentationDetents([.large])
                        .presentationDragIndicator(.hidden)
                        .presentationCornerRadius(34)
                        .presentationBackground(MeetingPalette.beige)
                }
            }
            .foregroundStyle(MeetingPalette.black)

            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.title3)
                TextField("Search folders", text: $query)
                    .font(.meetingDisplay(17, relativeTo: .body))
            }
            .padding(.horizontal, 18)
            .frame(height: 50)
            .background(MeetingPalette.white, in: Capsule())
            .overlay(Capsule().stroke(MeetingPalette.black))
            .foregroundStyle(MeetingPalette.black)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    ForEach(results) { folder in
                        Button { animateOpen(folder.id) } label: {
                            HStack(alignment: .top, spacing: 16) {
                                VStack(alignment: .leading, spacing: 16) {
                                    Label("FOLDER", systemImage: "folder.fill")
                                        .font(.meetingLabel(9))
                                        .tracking(1.2)
                                    Text(folder.name)
                                        .font(.meetingDisplay(27, relativeTo: .title2))
                                        .fontWeight(.medium)
                                        .lineLimit(2)
                                        .minimumScaleFactor(0.8)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("\(folderMeetingCounts[folder.id, default: 0])")
                                        .font(.meetingDisplay(24, relativeTo: .title2))
                                        .monospacedDigit()
                                    Text("MEETINGS")
                                        .font(.meetingLabel(8))
                                        .tracking(1)
                                    Spacer(minLength: 12)
                                    Image(systemName: "arrow.up.right")
                                        .font(.body)
                                        .accessibilityHidden(true)
                                }
                            }
                            .padding(20)
                            .padding(.top, 22)
                            .frame(maxWidth: .infinity, minHeight: 148, alignment: .leading)
                            .background {
                                FolderCardShape(openProgress: openingFolderID == folder.id ? 1 : 0)
                                    .fill(MeetingPalette.beige)
                            }
                            .overlay {
                                FolderCardShape(openProgress: openingFolderID == folder.id ? 1 : 0)
                                    .stroke(MeetingPalette.black, lineWidth: 1)
                            }
                            .background {
                                FolderCardShape()
                                    .fill(MeetingPalette.beige)
                                    .overlay {
                                        FolderCardShape()
                                            .stroke(MeetingPalette.black, lineWidth: 1)
                                    }
                                    .padding(.horizontal, 7)
                                    .opacity(openingFolderID == folder.id ? 1 : 0)
                            }
                            .contentShape(FolderCardShape())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(MeetingPalette.black)
                        .contextMenu {
                            Button("Rename", systemImage: "pencil") {
                                renameTarget = folder
                            }
                            Button("Delete Folder", systemImage: "trash", role: .destructive) {
                                delete(folder.id)
                            }
                        }
                    }

                    if results.isEmpty {
                        Text(folders.isEmpty ? "Create your first folder to keep related meetings together." : "No folders match “\(query)”.")
                            .font(.meetingDisplay(18, relativeTo: .body))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 18)
                    }
                }
                .padding(.vertical, 1)
                .padding(.bottom, 8)
            }
            .scrollIndicators(.hidden)


        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(MeetingPalette.beige)
        .toolbar(.hidden, for: .navigationBar)
        .onDisappear { openingFolderID = nil }
        .onChange(of: isActive) {
            if isActive {
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) { openingFolderID = nil }
            }
        }
        .onChange(of: query) { openingFolderID = nil }
        .sheet(item: $renameTarget) { folder in
            InteractiveRenameFolderSheet(folder: folder, rename: rename)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(MeetingPalette.beige)
        }
    }

    private func animateOpen(_ id: UUID) {
        guard openingFolderID == nil else { return }
        guard !reduceMotion else {
            open(id)
            return
        }

        withAnimation(.easeInOut(duration: 0.55), completionCriteria: .logicallyComplete) {
            openingFolderID = id
        } completion: {
            guard isActive, openingFolderID == id,
                  results.contains(where: { $0.id == id }) else { return }
            open(id)
        }
    }
}

/// A continuous folder outline with a raised tab and a softly sloped shoulder.
private struct FolderCardShape: Shape {
    var openProgress: CGFloat = 0

    var animatableData: CGFloat {
        get { openProgress }
        set { openProgress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let radius = min(18.0, rect.width / 8, rect.height / 8)
        let tabHeight = min(22.0, rect.height / 5) * (1 - openProgress)
        let shoulderCurve = 6 * (1 - openProgress)
        let tabEnd = rect.minX + rect.width * 0.38
        let shoulderEnd = tabEnd + tabHeight
        let left = rect.minX
        let right = rect.maxX
        let top = rect.minY + min(34, rect.height / 4) * openProgress
        let bottom = rect.maxY

        var path = Path()
        path.move(to: CGPoint(x: left + radius, y: top))
        path.addLine(to: CGPoint(x: tabEnd - 8, y: top))
        path.addQuadCurve(to: CGPoint(x: tabEnd + 4, y: top + shoulderCurve),
                          control: CGPoint(x: tabEnd, y: top))
        path.addLine(to: CGPoint(x: shoulderEnd - 4, y: top + tabHeight - shoulderCurve))
        path.addQuadCurve(to: CGPoint(x: shoulderEnd + 8, y: top + tabHeight),
                          control: CGPoint(x: shoulderEnd, y: top + tabHeight))
        path.addLine(to: CGPoint(x: right - radius, y: top + tabHeight))
        path.addQuadCurve(to: CGPoint(x: right, y: top + tabHeight + radius),
                          control: CGPoint(x: right, y: top + tabHeight))
        path.addLine(to: CGPoint(x: right, y: bottom - radius))
        path.addQuadCurve(to: CGPoint(x: right - radius, y: bottom),
                          control: CGPoint(x: right, y: bottom))
        path.addLine(to: CGPoint(x: left + radius, y: bottom))
        path.addQuadCurve(to: CGPoint(x: left, y: bottom - radius),
                          control: CGPoint(x: left, y: bottom))
        path.addLine(to: CGPoint(x: left, y: top + radius))
        path.addQuadCurve(to: CGPoint(x: left + radius, y: top),
                          control: CGPoint(x: left, y: top))
        path.closeSubpath()
        return path
    }
}

struct InteractiveCreateFolderSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var folderDescription = ""
    @State private var errorMessage: String?
    @FocusState private var nameIsFocused: Bool

    let create: (String, String) -> String?

    private var canCreate: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack {
                    GlassIconButton(
                        title: "Close create folder",
                        systemImage: "chevron.down",
                        size: 52,
                        action: close
                    )

                    Spacer()

                    Button("Create folder", action: createFolder)
                        .font(.meetingDisplay(17, relativeTo: .body))
                        .fontWeight(.medium)
                        .padding(.horizontal, 20)
                        .frame(minHeight: 52)
                        .background(canCreate ? MeetingPalette.brown : MeetingPalette.white, in: Capsule())
                        .foregroundStyle(MeetingPalette.black)
                        .overlay(Capsule().stroke(MeetingPalette.black, lineWidth: 1))
                        .disabled(!canCreate)
                }



                HStack(spacing: 14) {
                    Image(systemName: "folder.fill")
                        .font(.title3)
                        .frame(width: 52, height: 52)
                        .background(MeetingPalette.black, in: RoundedRectangle(cornerRadius: 17))
                        .foregroundStyle(MeetingPalette.brown)
                        .accessibilityHidden(true)

                    TextField("Folder name", text: $name)
                        .font(.meetingDisplay(20, relativeTo: .title3))
                        .focused($nameIsFocused)
                        .submitLabel(.done)
                        .onSubmit {
                            if canCreate {
                                createFolder()
                            }
                        }
                }
                .padding(14)
                .background(MeetingPalette.white, in: RoundedRectangle(cornerRadius: 24))
                .overlay(RoundedRectangle(cornerRadius: 24).stroke(MeetingPalette.black, lineWidth: 1))

                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.circle")
                        .font(.meetingDisplay(16, relativeTo: .body))
                        .foregroundStyle(MeetingPalette.darkBrown)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("DESCRIPTION")
                        .font(.meetingLabel(10))
                        .tracking(1.2)
                    TextField(
                        "What belongs in this folder?",
                        text: $folderDescription,
                        axis: .vertical
                    )
                    .font(.meetingDisplay(18, relativeTo: .body))
                    .lineLimit(4...7)
                }
                .padding(18)
                .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
                .background(MeetingPalette.white, in: RoundedRectangle(cornerRadius: 24))
                .overlay(RoundedRectangle(cornerRadius: 24).stroke(MeetingPalette.black, lineWidth: 1))

            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 34)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(MeetingPalette.beige.ignoresSafeArea())
        .foregroundStyle(MeetingPalette.black)
        .tint(MeetingPalette.darkBrown)
        .onAppear { nameIsFocused = true }
    }

    private func close() {
        dismiss()
    }

    private func createFolder() {
        errorMessage = create(name, folderDescription)
        if errorMessage == nil { dismiss() }
    }
}

#Preview("Folder Library") {
    InteractiveFolderLibraryScreen(
        folders: MeetingMockData.folders,
        folderMeetingCounts: Dictionary(uniqueKeysWithValues: MeetingMockData.folders.map {
            ($0.id, MeetingMockData.librarySnapshot.folderMeetingCount(id: $0.id))
        }),
        create: { _, _ in nil },
        rename: { _, _ in nil },
        delete: { _ in },
        open: { _ in }
    )
}

#Preview("Create Folder Sheet") {
    InteractiveCreateFolderSheet(create: { _, _ in nil })
}

private struct InteractiveRenameFolderSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var errorMessage: String?
    @FocusState private var nameIsFocused: Bool
    let folder: MeetingFolder
    let rename: (UUID, String) -> String?

    init(folder: MeetingFolder, rename: @escaping (UUID, String) -> String?) {
        self.folder = folder
        self.rename = rename
        _name = State(initialValue: folder.name)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("FOLDER NAME")
                        .font(.meetingLabel())
                        .tracking(1.2)
                    TextField("Folder name", text: $name)
                        .font(.meetingDisplay(22, relativeTo: .title3))
                        .padding(18)
                        .background(MeetingPalette.white, in: RoundedRectangle(cornerRadius: 20))
                        .overlay(RoundedRectangle(cornerRadius: 20).stroke(MeetingPalette.black))
                        .focused($nameIsFocused)
                        .submitLabel(.done)
                        .onSubmit(save)
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.circle")
                            .foregroundStyle(MeetingPalette.darkBrown)
                    }
                }
                .padding(24)
            }
            .background(MeetingPalette.beige.ignoresSafeArea())
            .navigationTitle("Rename folder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                }
            }
            .tint(MeetingPalette.darkBrown)
            .foregroundStyle(MeetingPalette.black)
            .onAppear { nameIsFocused = true }
        }
    }

    private func save() {
        errorMessage = rename(folder.id, name)
        if errorMessage == nil { dismiss() }
    }
}
