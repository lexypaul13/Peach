import SwiftUI

struct MeetingChatView: View {
    @Bindable var model: MeetingChatViewModel
    let dismiss: () -> Void
    @State private var showHistory = false
    @State private var showScope = false
    @State private var scopeSearch = ""
    @State private var source: ChatSource?
    @State private var deleteID: UUID?
    @FocusState private var composerFocused: Bool

    private var canSend: Bool {
        !model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && model.availability == nil
    }

    private var suggestionChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(["What were the main decisions?", "What action items are still open?", "Summarize my meetings this week"], id: \.self) { suggestion in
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
            TextField("What did we talk about yesterday?", text: $model.draft, axis: .vertical)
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
                .accessibilityLabel("Chat scope, \(model.scopeLabel)")
                Spacer(minLength: 8)
                if model.isBusy {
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
                            if model.conversation?.messages.isEmpty ?? true {
                                Text("Ask about your meetings").font(.title2.bold())
                                Text("Answers use saved meeting content, including personal notes. Everything stays on this device.").foregroundStyle(.secondary)
                            }
                            ForEach(model.conversation?.messages ?? []) { message in
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(message.isUser ? "You" : "Peach").font(.caption.bold())
                                    Text(message.status == .pending ? (model.visibleText.isEmpty ? message.text : model.visibleText) : message.text)
                                        .textSelection(.enabled)
                                    if message.status != .pending {
                                        if let notice = message.notice { Text(notice).font(.caption).foregroundStyle(.secondary) }
                                        if message.status != .complete { Label("Incomplete answer", systemImage: "exclamationmark.circle").font(.caption) }
                                        ForEach(Array(message.sources.enumerated()), id: \.element.id) { index, item in
                                            Button {
                                                source = model.currentSource(item)
                                            } label: {
                                                VStack(alignment: .leading, spacing: 3) {
                                                    Label("[s\(index + 1)] \(item.label)", systemImage: "text.quote")
                                                    if let state = model.sourceState(item) { Text(state).font(.caption) }
                                                }
                                            }
                                            .font(.caption)
                                            .disabled(model.currentSource(item) == nil)
                                        }
                                    }
                                }
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(message.isUser ? MeetingPalette.brown.opacity(0.22) : MeetingPalette.black.opacity(0.035), in: RoundedRectangle(cornerRadius: 16))
                            }
                            if let stage = model.stage { HStack { ProgressView(); Text(stage).font(.callout) } }
                            if let error = model.error { Label(error, systemImage: "exclamationmark.triangle").font(.callout) }
                            if let last = model.conversation?.messages.last, !last.isUser, [.failed, .interrupted].contains(last.status) || (!model.isBusy && last.status == .pending) {
                                Button("Retry answer", systemImage: "arrow.clockwise") { model.retry() }
                                    .disabled(model.isBusy || model.availability != nil)
                            }
                            Color.clear.frame(height: 1).id("chat-bottom")
                        }
                        .padding(18)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: model.conversation?.messages.count) { proxy.scrollTo("chat-bottom", anchor: .bottom) }
                    .onChange(of: composerFocused) { if composerFocused { proxy.scrollTo("chat-bottom", anchor: .bottom) } }
                }
                if let message = model.availability { Text(message).font(.caption).padding(.horizontal, 18) }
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
                        if let id = model.selectedID { Button("Delete conversation", systemImage: "trash", role: .destructive) { deleteID = id } }
                    } label: { Image(systemName: "ellipsis") }
                    .accessibilityLabel("Chat actions")
                }
            }
            .sheet(isPresented: $showHistory) {
                NavigationStack {
                    List {
                        if model.history.isEmpty { Text("No saved conversations yet.") }
                        ForEach(model.history) { chat in
                            Button { model.select(chat); showHistory = false } label: {
                                VStack(alignment: .leading) { Text(chat.title); Text(chat.updatedAt, style: .date).font(.caption) }
                            }
                            .accessibilityIdentifier("chat-history-" + chat.id.uuidString)
                            .swipeActions { Button("Delete", role: .destructive) { model.delete(chat.id) } }
                        }
                    }
                    .scrollContentBackground(.hidden).background(MeetingPalette.beige)
                    .navigationTitle("Chat history")
                    .toolbar { Button("Done") { showHistory = false } }
                }
            }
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
