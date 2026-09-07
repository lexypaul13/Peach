import SwiftUI

struct PeachInteractiveAppFlow: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var viewModel: PeachAppViewModel

    init(viewModel: PeachAppViewModel) {
        _viewModel = State(initialValue: viewModel)
    }

    var body: some View {
        @Bindable var router = viewModel.router

        ZStack {
            TabView(selection: $router.selectedTab) {
                Tab("Meetings", systemImage: "text.page", value: PeachAppTab.meetings) {
                    tabNavigation(.meetings)
                }
                Tab("Folders", systemImage: "folder", value: PeachAppTab.folders) {
                    tabNavigation(.folders)
                }
                Tab("Search", systemImage: "magnifyingglass", value: PeachAppTab.search) {
                    tabNavigation(.search)
                }
            }
            .tint(MeetingPalette.darkBrown)
            .blur(radius: router.isAssistantPresented ? 10 : 0)
            .brightness(router.isAssistantPresented ? -0.16 : 0)
            .allowsHitTesting(!router.isAssistantPresented)
            .accessibilityHidden(router.isAssistantPresented)

            if let entryMode = router.assistantEntryMode {
                InteractiveAssistantOverlay(
                    conversation: viewModel.assistantConversation,
                    entryMode: entryMode,
                    dismiss: {
                        withAnimation(.easeOut(duration: 0.2)) {
                            router.dismissAssistant()
                        }
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.99)))
                .zIndex(20)
            }
        }
        .sheet(isPresented: $viewModel.isChatPresented) {
            if let chat = viewModel.meetingChat { MeetingChatView(model: chat) { viewModel.isChatPresented = false } }
        }
        .animation(.easeOut(duration: 0.22), value: router.isAssistantPresented)
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            viewModel.aiCoordinator?.pauseForMemoryPressure()
        }
        #endif
        .task { await viewModel.aiCoordinator?.installer.check() }
        .onChange(of: scenePhase) {
            viewModel.aiCoordinator?.foreground = scenePhase == .active
            viewModel.checkpointRecording()
            if scenePhase == .active { viewModel.refreshRecoveryState() }
        }
    }

    @ViewBuilder
    private func bottomAccessory(router: AppRouter) -> some View {
        if router.path.isEmpty {
            VStack(spacing: 8) {
                if let recording = viewModel.activeRecording {
                    MockActiveRecordingPill(session: recording, open: viewModel.openRecording)
                }

                if viewModel.activeRecording == nil {
                    GlassEffectContainer(spacing: 16) {
                        HStack(spacing: 16) {
                            Button("Ask Peach", systemImage: "sparkles") { viewModel.openChat() }
                            Spacer(minLength: 8)
                            Button("Record meeting", systemImage: "mic.fill", action: viewModel.openRecording)
                        }
                        .font(.meetingDisplay(17, relativeTo: .body))
                        .foregroundStyle(Color.primary)
                        .buttonStyle(.glass)
                        .buttonBorderShape(.capsule)
                        .controlSize(.large)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 10)
            .background(MeetingPalette.beige)
        } else if let recording = viewModel.activeRecording, router.path.last != .record {
            MockActiveRecordingPill(session: recording, open: viewModel.openRecording)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
        }
    }

    @ViewBuilder
    private func destination(for route: PeachAppRoute) -> some View {
        switch route {
        case .record:
            if let recording = viewModel.activeRecording {
                InteractiveRecordingScreen(
                    session: recording,
                    minimize: viewModel.minimizeRecording,
                    finish: viewModel.finishRecording,
                    discard: viewModel.discardRecording,
                    importFile: { await viewModel.importAttachment($0, into: nil) }
                )
            } else {
                InteractiveMissingRecordingScreen(returnHome: viewModel.router.returnHome)
            }
        case .settings:
            LocalSettingsView(viewModel: viewModel)
        case .recentlyDeleted:
            RecentlyDeletedView(
                meetings: viewModel.recentlyDeleted,
                deletedDates: viewModel.library.deletionMetadata.mapValues(\.deletedAt),
                restore: viewModel.restoreMeeting,
                permanentlyDelete: viewModel.permanentlyDeleteMeeting
            )
            .onAppear { viewModel.refreshRecoveryState() }
        case .search:
            InteractiveStandaloneSearchScreen(
                meetings: viewModel.meetings,
                dismiss: viewModel.router.goBack,
                open: { viewModel.openMeeting($0, replacingPath: true) },
                delete: viewModel.deleteMeeting
            )
        case .folder(let id):
            folderDetail(id: id)
        case .meeting(let id):
            detail(id: id)
        }
    }

    private func tabNavigation(_ tab: PeachAppTab) -> some View {
        let router = viewModel.router
        return NavigationStack(path: Binding(
            get: { router.navigationPath(for: tab) },
            set: { router.setNavigationPath($0, for: tab) }
        )) {
            tabRoot(tab)
                .navigationDestination(for: PeachAppRoute.self) { route in
                    destination(for: route)
                }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if router.selectedTab == tab {
                VStack(spacing: 0) {
                    if let message = viewModel.undoMessage {
                        HStack(spacing: 16) {
                            Text(message)
                                .font(.meetingDisplay(15, relativeTo: .body))
                            Spacer(minLength: 8)
                            Button("Undo", action: viewModel.undoLastOperation)
                                .fontWeight(.semibold)
                                .frame(minHeight: 44)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 6)
                        .foregroundStyle(MeetingPalette.white)
                        .background(MeetingPalette.black, in: RoundedRectangle(cornerRadius: 18))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                    bottomAccessory(router: router)
                }
                .background(MeetingPalette.beige)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if router.selectedTab == tab, let error = viewModel.operationError {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "exclamationmark.circle")
                        .accessibilityHidden(true)
                    Text(error)
                        .font(.meetingDisplay(15, relativeTo: .body))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Dismiss error", systemImage: "xmark", action: viewModel.dismissOperationError)
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .padding(12)
                .foregroundStyle(MeetingPalette.black)
                .background(MeetingPalette.brown.opacity(0.25))
                .accessibilityElement(children: .contain)
            }
        }
        .toolbarBackground(MeetingPalette.beige, for: .tabBar)
        .toolbarBackgroundVisibility(.visible, for: .tabBar)
    }

    @ViewBuilder
    private func tabRoot(_ tab: PeachAppTab) -> some View {
        switch tab {
        case .meetings:
            InteractiveHomeScreen(
                meetings: viewModel.meetings,
                folders: viewModel.folders,
                recentlyDeleted: viewModel.recentlyDeleted,
                openMeeting: { viewModel.openMeeting($0) },
                togglePin: viewModel.togglePin,
                delete: viewModel.deleteMeeting,
                move: viewModel.moveMeeting,
                openSettings: { viewModel.router.path.append(.settings) },
                openRecentlyDeleted: { viewModel.router.path.append(.recentlyDeleted) }
            )
        case .folders:
            folderLibraryContent
        case .search:
            InteractiveStandaloneSearchScreen(
                meetings: viewModel.meetings,
                showsBackButton: false,
                dismiss: { },
                open: { viewModel.openMeeting($0) },
                delete: viewModel.deleteMeeting
            )
        }
    }

    private var selectedFolderID: UUID? {
        guard case .folder(let id) = viewModel.router.path(for: .folders).first else { return nil }
        return id
    }

    private var folderLibraryContent: some View {
        ZStack {
            MeetingPalette.beige.ignoresSafeArea()

            InteractiveFolderLibraryScreen(
                folders: viewModel.folders,
                folderMeetingCounts: Dictionary(uniqueKeysWithValues: viewModel.folders.map {
                    ($0.id, viewModel.library.folderMeetingCount(id: $0.id))
                }),
                create: viewModel.createFolder,
                rename: viewModel.renameFolder,
                delete: viewModel.deleteFolder,
                open: { id in
                    withAnimation(.easeInOut(duration: reduceMotion ? 0.15 : 0.45)) {
                        viewModel.openFolder(id)
                    }
                },
                isActive: selectedFolderID == nil
            )
            .opacity(selectedFolderID == nil ? 1 : 0)
            .allowsHitTesting(selectedFolderID == nil)
            .accessibilityHidden(selectedFolderID != nil)

            if let id = selectedFolderID {
                folderDetail(id: id, returnToFolders: {
                    withAnimation(.easeInOut(duration: reduceMotion ? 0.15 : 0.45)) {
                        viewModel.router.setPath([], for: .folders)
                    }
                })
                .id(id)
                .transition(.opacity)
                .zIndex(1)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    @ViewBuilder
    private func detail(id: UUID) -> some View {
        if let meeting = viewModel.meeting(id: id) {
            InteractiveMeetingDetailScreen(
                meeting: meeting,
                processingPhase: viewModel.processingPhases[id],
                folders: viewModel.folders,
                isPinned: meeting.isPinned,
                togglePin: { viewModel.togglePin(id) },
                rename: { viewModel.renameMeeting(id, $0) },
                move: { viewModel.moveMeeting(id, $0) },
                addAttachment: { viewModel.addAttachment(id) },
                delete: {
                    viewModel.deleteMeeting(id)
                    if viewModel.meeting(id: id) == nil {
                        viewModel.router.goBack()
                    }
                },
                files: viewModel.localFiles,
                recordingInProgress: viewModel.activeRecording?.isPaused == false,
                saveNotes: { viewModel.updateNotes(id, $0) },
                saveSection: { viewModel.updateSection(id, $0) },
                aiCoordinator: viewModel.aiCoordinator,
                acceptDraft: { viewModel.acceptAIDraft(id) },
                askMeeting: { viewModel.openChat(scope: .meeting(id)) },
                toggleAction: { viewModel.toggleActionItem(id, $0) },
                importFile: { await viewModel.importAttachment($0, into: id) },
                removeAttachment: { viewModel.removeAttachment($0, from: id) }
            )
        } else {
            InteractiveMissingMeetingScreen()
        }
    }

    @ViewBuilder
    private func folderDetail(id: UUID, returnToFolders: (() -> Void)? = nil) -> some View {
        if let folder = viewModel.folder(id: id) {
            InteractiveFolderDetailScreen(
                folder: folder,
                meetings: viewModel.meetings(in: id),
                open: { viewModel.openMeeting($0) },
                remove: { viewModel.removeMeeting($0, from: id) },
                togglePin: viewModel.togglePin,
                delete: viewModel.deleteMeeting,
                returnToFolders: returnToFolders
            )
        } else {
            InteractiveMissingMeetingScreen()
        }
    }
}

@MainActor
private final class PreviewMeetingProcessor: MeetingProcessingProtocol {
    let phases: [MeetingProcessingPhase] = [
        .transcribing,
        .summarizing,
        .extractingActions,
        .complete
    ]

    func waitForNextPhase() async throws { }
}

@MainActor
private struct PreviewDateProvider: DateProviding {
    let now = Date(timeIntervalSince1970: 1_788_480_000)
}

#Preview("Interactive App Flow") {
    let snapshot = MeetingMockData.librarySnapshot
    let viewModel = PeachAppViewModel(
        repository: InMemoryMeetingLibraryRepository(snapshot: snapshot),
        processor: PreviewMeetingProcessor(),
        dateProvider: PreviewDateProvider()
    )

    PeachInteractiveAppFlow(viewModel: viewModel)
}
