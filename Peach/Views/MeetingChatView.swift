import SwiftUI

struct MeetingChatView: View {
    @Bindable var model: MeetingChatViewModel
    let dismiss: () -> Void
    var exporter: any ConversationExporting = LocalConversationExporter()
    var openAISetup: (() -> Void)?
    @State private var showHistory = false
    @State private var showScope = false
    @State private var scopeSearch = ""
    @State private var source: ChatSource?
    @State private var deleteID: UUID?
    @State private var exportSnapshot: ConversationExportSnapshot?
    @FocusState private var composerFocused: Bool
    @State private var followsAnswer = true
    @State private var nearBottom = true

    private var canSend: Bool {
        !model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && model.availability == nil && !model.isBusy
    }

    private var suggestionChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(["What can you help me with?", "What were the main decisions?", "What action items are still open?", "Summarize my meetings this week"], id: \.self) { suggestion in
                    Button(suggestion) { model.draft = suggestion; composerFocused = true }
                        .font(.meetingDisplay(15, relativeTo: .subheadline))
                        .foregroundStyle(MeetingPalette.black)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(MeetingPalette.brown.opacity(0.18), in: Capsule())
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
        .padding(.bottom, 10)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Ask Peach a question…", text: $model.draft, axis: .vertical)
                .lineLimit(1...5)
                .focused($composerFocused)
                .font(.meetingDisplay(17, relativeTo: .body))
                .submitLabel(.send)
                .onSubmit { model.send() }
                .accessibilityLabel("Chat question")
                .padding(.horizontal, 4)
                .padding(.top, 4)
            HStack(spacing: 10) {
                Button { showScope = true } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "folder")
                        Text(model.scopeLabel).lineLimit(1)
                        Image(systemName: "chevron.down").font(.caption2)
                    }
                    .font(.meetingDisplay(15, relativeTo: .subheadline))
                    .foregroundStyle(MeetingPalette.black)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(MeetingPalette.brown.opacity(0.18), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.scopeLabel)
                Spacer(minLength: 8)
                if model.isResponding {
                    Button { model.stop() } label: { composerIcon("stop.fill", enabled: true) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Stop answer")
                } else {
                    Button { model.send() } label: { composerIcon("arrow.up", enabled: canSend) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Send")
                        .accessibilityIdentifier("chat-send")
                        .disabled(!canSend)
                }
            }
        }
        .padding(14)
        .background(MeetingPalette.white, in: RoundedRectangle(cornerRadius: 28))
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }

    private func composerIcon(_ symbol: String, enabled: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(MeetingPalette.white)
            .frame(width: 44, height: 44)
            .background(enabled ? MeetingPalette.darkBrown : MeetingPalette.brown.opacity(0.45), in: Circle())
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 20) {
                            if model.isPreview {
                                Text("Preview mode · sample responses").font(.caption).foregroundStyle(.secondary)
                            }
                            if model.conversation?.messages.isEmpty ?? true {
                                Text("What's on your mind?").font(.title2.bold())
                                Text("Ask a general question, explore an idea, or find something in your saved meetings and personal notes. Everything stays on this device.").foregroundStyle(.secondary)
                            }
                            ForEach(model.conversation?.messages ?? []) { message in
                                if message.isUser {
                                    Text(message.text)
                                        .font(.meetingDisplay(17, relativeTo: .body))
                                        .textSelection(.enabled)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 12)
                                        .background(MeetingPalette.brown.opacity(0.22), in: RoundedRectangle(cornerRadius: 20))
                                        .frame(maxWidth: .infinity, alignment: .trailing)
                                        .padding(.leading, 36)
                                } else {
                                    let latest = message.id == model.conversation?.messages.last?.id
                                    ChatReplyView(message: message,
                                        streamingText: model.visibleText,
                                        isResponding: latest && model.isResponding && message.status == .pending,
                                        stage: latest ? model.stage : nil,
                                        allowsRetry: latest,
                                        retryEnabled: !model.isBusy && model.availability == nil,
                                        retry: model.retry,
                                        openSource: { source = model.currentSource($0) },
                                        sourceState: model.sourceState,
                                        sourceAvailable: { model.currentSource($0) != nil })
                                }
                            }
                            if let error = model.standaloneError {
                                HStack(alignment: .top, spacing: 12) {
                                    Label(error, systemImage: "exclamationmark.circle").font(.callout)
                                    Spacer(minLength: 0)
                                    Button("Dismiss", systemImage: "xmark", action: model.dismissStandaloneError)
                                        .labelStyle(.iconOnly)
                                        .frame(minWidth: 44, minHeight: 44)
                                }
                                .accessibilityIdentifier("chat-standalone-error")
                            }
                            Color.clear.frame(height: 1).id("chat-bottom")
                        }
                        .padding(18)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onScrollGeometryChange(for: Bool.self) { geometry in
                        geometry.contentSize.height - geometry.visibleRect.maxY < 80
                    } action: { _, atBottom in nearBottom = atBottom }
                    .onScrollPhaseChange { _, phase in
                        if phase == .interacting { followsAnswer = false }
                        if phase == .idle && nearBottom { followsAnswer = true }
                    }
                    .onChange(of: model.conversation?.messages.count) {
                        followsAnswer = true
                        proxy.scrollTo("chat-bottom", anchor: .bottom)
                    }
                    .onChange(of: model.visibleText) {
                        if followsAnswer { proxy.scrollTo("chat-bottom", anchor: .bottom) }
                    }
                    .onChange(of: composerFocused) {
                        if composerFocused { followsAnswer = true; proxy.scrollTo("chat-bottom", anchor: .bottom) }
                    }
                }
                if let message = model.availability { Text(message).font(.caption).padding(.horizontal, 18) }
                if model.availability?.contains("Finish AI setup") == true, let openAISetup {
                    Button("Finish AI setup", systemImage: "arrow.down.circle", action: openAISetup).padding(12)
                }
                if model.conversation?.messages.isEmpty ?? true { suggestionChips }
                composer
            }
            .background(MeetingPalette.beige)
            .foregroundStyle(MeetingPalette.black)
            .navigationTitle("Ask Peach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", action: dismiss).labelStyle(.iconOnly) }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("New chat", systemImage: "square.and.pencil") { model.newChat() }
                        Button("History", systemImage: "clock") { showHistory = true }
                        Button("Export conversation", systemImage: "square.and.arrow.up") {
                            guard let chat = model.conversation, !model.isBusy, !chat.messages.isEmpty else { return }
                            exportSnapshot = ConversationExportSnapshot(conversation: chat, meetings: model.meetings)
                        }
                        .disabled(model.isBusy || model.conversation?.messages.isEmpty != false)
                        if let id = model.selectedID { Button("Delete conversation", systemImage: "trash", role: .destructive) { deleteID = id } }
                    } label: { Image(systemName: "ellipsis") }
                    .accessibilityLabel("Chat actions")
                }
            }
            .sheet(isPresented: $showHistory) { ConversationHistoryView(model: model) }
            .sheet(item: $exportSnapshot) { ConversationExportView(snapshot: $0, exporter: exporter) }
            .sheet(isPresented: $showScope) {
                NavigationStack {
                    List {
                        Button("All meetings") { model.newChat(scope: .allMeetings); showScope = false }
                        ForEach(model.meetings.filter { scopeSearch.isEmpty || $0.title.localizedCaseInsensitiveContains(scopeSearch) }) { meeting in
                            Button(meeting.title) { model.newChat(scope: .meeting(meeting.id)); showScope = false }
                        }
                    }
                    .scrollContentBackground(.hidden).background(MeetingPalette.beige)
                    .searchable(text: $scopeSearch)
                    .navigationTitle("Choose meeting scope")
                    .toolbar { Button("Cancel") { showScope = false } }
                }
            }
            .sheet(item: $source) { item in
                NavigationStack {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            Text(item.meetingTitle).font(.title2.bold())
                            Text(item.section + (item.timestamp.map { " · " + $0 } ?? "")).font(.caption)
                            Text(item.text).textSelection(.enabled)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
                    }.background(MeetingPalette.beige)
                    .navigationTitle("Source")
                    .toolbar { Button("Done") { source = nil } }
                }
            }
            .confirmationDialog("Delete this conversation?", isPresented: Binding(get: { deleteID != nil }, set: { if !$0 { deleteID = nil } })) {
                Button("Delete conversation", role: .destructive) { if let deleteID { model.delete(deleteID) }; deleteID = nil }
            }
        }
        .tint(MeetingPalette.darkBrown)
    }
}
