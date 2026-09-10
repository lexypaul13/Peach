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
            rootNavigation
                .animation(reduceMotion ? .easeOut(duration: 0.15) : .smooth(duration: 0.28),
                           value: router.canShowRecordingStrip)
                .blur(radius: router.isAssistantPresented ? 10 : 0)
                .brightness(router.isAssistantPresented ? -0.16 : 0)
                .allowsHitTesting(!router.isAssistantPresented && !router.isFolderDrawerPresented)
                .accessibilityHidden(router.isAssistantPresented || router.isFolderDrawerPresented)

            folderDrawer
                .zIndex(10)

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
        .sheet(isPresented: recordingPresented, onDismiss: router.recordingSheetDidDismiss) {
            recordingSheet
        }
        .sheet(isPresented: chatPresented(inRecordingSheet: false)) {
            chatSheet
        }
        .sheet(isPresented: setupPresented(inRecordingSheet: false)) { setupScreen }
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

    private var recordingPresented: Binding<Bool> {
        Binding(
            get: { viewModel.router.isRecordingPresented },
            set: { presented in
                if !presented { viewModel.minimizeRecording() }
            }
        )
    }

    private var recordingSheet: some View {
        NavigationStack {
            Group {
                if let id = viewModel.router.completedRecordingMeetingID {
                    detail(id: id, closeRecordingDetail: viewModel.minimizeRecording)
                        .transition(.opacity)
                } else if let recording = viewModel.activeRecording {
                    InteractiveRecordingScreen(
                        session: recording,
                        minimize: viewModel.minimizeRecording,
                        finish: viewModel.finishRecording,
                        discard: viewModel.discardRecording,
                        importFile: { await viewModel.importAttachment($0, into: nil) }
                    )
                    .transition(.opacity)
                } else {
                    MeetingPalette.beige.ignoresSafeArea()
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { errorBanner }
            .animation(.easeInOut(duration: reduceMotion ? 0 : 0.2), value: viewModel.router.completedRecordingMeetingID)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.hidden)
        .presentationCornerRadius(34)
        .presentationBackground(MeetingPalette.beige)
        .sheet(isPresented: chatPresented(inRecordingSheet: true)) { chatSheet }
        .sheet(isPresented: setupPresented(inRecordingSheet: true)) { setupScreen }
    }

    private func setupPresented(inRecordingSheet: Bool, inChat: Bool = false) -> Binding<Bool> {
        Binding(get: {
            viewModel.isAISetupPresented && viewModel.isChatPresented == inChat &&
                (inChat || viewModel.router.isRecordingPresented == inRecordingSheet)
        }, set: { if !$0 { viewModel.isAISetupPresented = false } })
    }
    private var setupScreen: some View {
        AISetupScreen(installer: viewModel.aiCoordinator?.installer, initializationError: viewModel.operationError,
            retryInitialization: viewModel.retryAIInitialization,
            complete: { viewModel.isAISetupPresented = false }, close: { viewModel.isAISetupPresented = false })
    }

    private func chatPresented(inRecordingSheet: Bool) -> Binding<Bool> {
        Binding(
            get: { viewModel.isChatPresented && viewModel.router.isRecordingPresented == inRecordingSheet },
            set: { if !$0 { viewModel.isChatPresented = false } }
        )
    }

    @ViewBuilder
    private var chatSheet: some View {
        if let chat = viewModel.meetingChat {
            MeetingChatView(model: chat, dismiss: { viewModel.isChatPresented = false }, openAISetup: { viewModel.isAISetupPresented = true })
                .sheet(isPresented: setupPresented(inRecordingSheet: false, inChat: true)) { setupScreen }
        }
    }

    @ViewBuilder
    private func destination(for route: PeachAppRoute) -> some View {
        switch route {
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
            folderDetail(id: id, returnToFolders: { viewModel.router.goBack() })
        case .meeting(let id):
            detail(id: id)
        }
    }

    /// One stack. The router keeps its per-tab model, but the UI only ever uses `.meetings`.
    private var rootNavigation: some View {
        let router = viewModel.router
        return NavigationStack(path: Binding(
            get: { router.navigationPath(for: .meetings) },
            set: { router.setNavigationPath($0, for: .meetings) }
        )) {
            InteractiveHomeScreen(
                meetings: viewModel.meetings,
                folders: viewModel.folders,
                recentlyDeleted: viewModel.recentlyDeleted,
                openMeeting: { viewModel.openMeeting($0) },
                togglePin: viewModel.togglePin,
                delete: viewModel.deleteMeeting,
                move: viewModel.moveMeeting,
                openSettings: { viewModel.router.path.append(.settings) },
                openRecentlyDeleted: { viewModel.router.path.append(.recentlyDeleted) },
                openFolders: viewModel.presentFolders,
                openSearch: viewModel.openSearch,
                activeRecording: viewModel.activeRecording,
                openRecording: viewModel.openRecording,
                needsAISetup: viewModel.needsAISetup,
                openAISetup: { viewModel.isAISetupPresented = true }
            )
            // Insets belong to the root content: on the NavigationStack they are not
            // picked up once the navigation bar is hidden, so the banner and the
            // floating controls end up drawn over the list instead of insetting it.
            .safeAreaInset(edge: .top, spacing: 0) { errorBanner }
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomControls }
            .navigationDestination(for: PeachAppRoute.self) { route in
                destination(for: route)
                    .safeAreaInset(edge: .top, spacing: 0) { errorBanner }
                    .safeAreaInset(edge: .bottom, spacing: 0) { recordingStrip }
            }
        }
    }

    /// Replaces the tab bar: a floating Ask pill and a new-recording action, root only.
    @ViewBuilder
    private var bottomControls: some View {
        VStack(spacing: 8) {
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
            }
            if viewModel.router.path.isEmpty {
                    HStack(spacing: 12) {
                        Button { viewModel.openChat() } label: {
                            Label("Ask Peach", systemImage: "sparkles")
                                .font(.meetingDisplay(17, relativeTo: .body))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                                .padding(.horizontal, 22)
                                .background(MeetingPalette.white, in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(MeetingPalette.black)
                        .accessibilityLabel("Ask Peach about your meetings")
                        .accessibilityIdentifier("Ask Peach")
                        if viewModel.activeRecording == nil {
                        Button(action: viewModel.openRecording) {
                            Image(systemName: "plus")
                                .font(.system(size: 24, weight: .medium))
                                .foregroundStyle(MeetingPalette.white)
                                .frame(width: 56, height: 56)
                                .background(MeetingPalette.darkBrown, in: Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Record meeting")
                        .accessibilityIdentifier("new-recording")
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
            }
            recordingStrip
        }
    }

    @ViewBuilder
    private var recordingStrip: some View {
        if let recording = viewModel.activeRecording, viewModel.router.canShowRecordingStrip {
            CompactRecordingStrip(session: recording, open: viewModel.openRecording)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private var errorBanner: some View {
        if let error = viewModel.operationError {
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

    private var folderDrawer: some View {
        ZStack(alignment: .leading) {
            if viewModel.router.isFolderDrawerPresented {
                // Fade the backdrop in place while the panel slides independently.
                Button(action: viewModel.dismissFolders) {
                    MeetingPalette.black.opacity(0.28)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close folders")
                .transition(.opacity)
                .zIndex(0)

                InteractiveFolderLibraryScreen(
                    folders: viewModel.folders,
                    folderMeetingCounts: Dictionary(uniqueKeysWithValues: viewModel.folders.map {
                        ($0.id, viewModel.library.folderMeetingCount(id: $0.id))
                    }),
                    create: viewModel.createFolder,
                    rename: viewModel.renameFolder,
                    delete: viewModel.deleteFolder,
                    open: { viewModel.openFolder($0) }
                )
                .frame(maxWidth: 340)
                .background(MeetingPalette.beige.ignoresSafeArea())
                .transition(reduceMotion ? .opacity : .move(edge: .leading))
                .zIndex(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .smooth(duration: 0.28),
                   value: viewModel.router.isFolderDrawerPresented)
        .allowsHitTesting(viewModel.router.isFolderDrawerPresented)
        .accessibilityHidden(!viewModel.router.isFolderDrawerPresented)
    }

    @ViewBuilder
    private func detail(id: UUID, closeRecordingDetail: (() -> Void)? = nil) -> some View {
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
                        if let closeRecordingDetail { closeRecordingDetail() }
                        else { viewModel.router.goBack() }
                    }
                },
                files: viewModel.localFiles,
                recordingInProgress: viewModel.activeRecording?.isPaused == false,
                saveSection: { viewModel.updateSection(id, $0) },
                aiCoordinator: viewModel.aiCoordinator,
                acceptDraft: { viewModel.acceptAIDraft(id) },
                askMeeting: { viewModel.openChat(scope: .meeting(id)) },
                openAISetup: { viewModel.isAISetupPresented = true },
                importFile: { await viewModel.importAttachment($0, into: id) },
                removeAttachment: { viewModel.removeAttachment($0, from: id) },
                closeRecordingDetail: closeRecordingDetail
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
