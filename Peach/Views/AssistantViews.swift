import SwiftUI

struct HomeAssistantComposer: View {
    @Bindable var conversation: AssistantConversationViewModel
    @FocusState private var isFocused: Bool

    let showsRecordAction: Bool
    let openTyping: () -> Void
    let openListening: () -> Void
    let startRecording: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .foregroundStyle(MeetingPalette.brown)

                TextField(
                    "Ask anything about your meetings",
                    text: $conversation.draft,
                    prompt: Text("Ask anything about your meetings")
                        .foregroundStyle(MeetingPalette.black.opacity(0.55))
                )
                .textInputAutocapitalization(.sentences)
                .submitLabel(.send)
                .focused($isFocused)
                .foregroundStyle(MeetingPalette.black)
                .onSubmit {
                    openTyping()
                    conversation.submitDraft()
                }

                Button {
                    conversation.startListening()
                    openListening()
                } label: {
                    Image(systemName: "mic.fill")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .foregroundStyle(MeetingPalette.black)
                        .background(MeetingPalette.brown, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Ask Peach by voice")
                .accessibilityHint("Opens a simulated listening conversation")
            }
            .padding(.leading, 18)
            .padding(.trailing, 4)
            .padding(.vertical, 4)
            .background(MeetingPalette.beige, in: Capsule())
            .overlay {
                Capsule()
                    .stroke(MeetingPalette.black.opacity(0.22), lineWidth: 1)
            }

            if showsRecordAction {
                Button(action: startRecording) {
                    Image(systemName: "plus")
                        .font(.title3.weight(.medium))
                        .frame(width: 52, height: 52)
                        .foregroundStyle(MeetingPalette.black)
                        .background(MeetingPalette.brown, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Start mock recording")
                .accessibilityHint("Opens a new simulated meeting workspace")
            }
        }
        .onChange(of: isFocused) { _, focused in
            guard focused else { return }
            isFocused = false
            openTyping()
        }
    }
}

struct InteractiveAssistantOverlay: View {
    @Bindable var conversation: AssistantConversationViewModel
    @FocusState private var composerFocused: Bool

    let entryMode: AssistantEntryMode
    let dismiss: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        introduction

                        ForEach(conversation.messages) { message in
                            AssistantMessageRow(message: message)
                                .id(message.id)
                        }

                        if conversation.phase != .idle {
                            AssistantActivityIndicator(phase: conversation.phase)
                                .id("assistant-activity")
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: conversation.messages.count) { _, _ in
                    withAnimation(.easeOut(duration: 0.25)) {
                        proxy.scrollTo("assistant-activity", anchor: .bottom)
                    }
                }
            }

            assistantComposer
        }
        .foregroundStyle(MeetingPalette.black)
        .background(MeetingPalette.beige.ignoresSafeArea())
        .defaultFocus($composerFocused, entryMode == .typing)
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        HStack(spacing: 12) {
            GlassIconButton(
                title: "Close Ask Peach",
                systemImage: "xmark"
            ) {
                conversation.cancelListening()
                dismiss()
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Ask Peach")
                    .font(.meetingDisplay(21, relativeTo: .title3).weight(.semibold))
                Label("All meetings · mock", systemImage: "lock.fill")
                    .font(.meetingLabel(10))
                    .foregroundStyle(MeetingPalette.black.opacity(0.58))
                    .accessibilityLabel("Using all mock meetings")
            }

            Spacer()

            Image(systemName: "sparkles")
                .font(.title3)
                .foregroundStyle(MeetingPalette.brown)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(MeetingPalette.black.opacity(0.18))
                .frame(height: 1)
        }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 18) {
            if conversation.messages.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Talk through your\nmeeting memory.")
                        .font(.meetingDisplay(38).weight(.medium))
                        .tracking(-1)
                    Text("This prototype answers from the meetings already inside Peach. It never changes your notes.")
                        .font(.meetingDisplay(17, relativeTo: .body))
                        .foregroundStyle(MeetingPalette.black.opacity(0.62))
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 9) {
                    Text("TRY ASKING")
                        .font(.meetingLabel(10))
                        .tracking(1.4)
                        .foregroundStyle(MeetingPalette.brown)

                    ForEach(AssistantConversationViewModel.suggestions, id: \.self) { suggestion in
                        Button {
                            composerFocused = false
                            conversation.submitSuggestion(suggestion)
                        } label: {
                            HStack(spacing: 12) {
                                Text(suggestion)
                                    .font(.meetingDisplay(16, relativeTo: .body))
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 12)
                                Image(systemName: "arrow.up.right")
                            }
                            .foregroundStyle(MeetingPalette.black)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .background(MeetingPalette.white.opacity(0.62), in: RoundedRectangle(cornerRadius: 20))
                            .overlay {
                                RoundedRectangle(cornerRadius: 20)
                                    .stroke(MeetingPalette.black.opacity(0.12), lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.top, 12)
    }

    private var assistantComposer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField(
                "Ask anything about your meetings",
                text: $conversation.draft,
                prompt: Text("Ask anything about your meetings")
                    .foregroundStyle(MeetingPalette.black.opacity(0.55)),
                axis: .vertical
            )
            .lineLimit(1...4)
            .focused($composerFocused)
            .submitLabel(.send)
            .onSubmit { conversation.submitDraft() }
            .onChange(of: composerFocused) { _, focused in
                if focused { conversation.cancelListening() }
            }
            .disabled(conversation.isBusy)
            .foregroundStyle(MeetingPalette.black)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .background(MeetingPalette.beige, in: RoundedRectangle(cornerRadius: 24))
            .overlay {
                RoundedRectangle(cornerRadius: 24)
                    .stroke(MeetingPalette.black.opacity(0.12), lineWidth: 1)
            }

            Button {
                if conversation.isDraftEmpty {
                    composerFocused = false
                    conversation.toggleListening()
                } else {
                    conversation.submitDraft()
                }
            } label: {
                Image(systemName: conversation.isDraftEmpty ? microphoneSymbol : "arrow.up")
                    .contentTransition(.symbolEffect(.replace))
                    .font(.body.weight(.bold))
                    .frame(width: 52, height: 52)
                    .foregroundStyle(MeetingPalette.black)
                    .background(MeetingPalette.brown, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(conversation.isBusy)
            .opacity(conversation.isBusy ? 0.5 : 1)
            .accessibilityLabel(composerActionLabel)
            .accessibilityValue(conversation.phase.accessibilityDescription)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(MeetingPalette.beige)
    }

    private var microphoneSymbol: String {
        conversation.phase == .listening ? "stop.fill" : "mic.fill"
    }

    private var composerActionLabel: String {
        if !conversation.isDraftEmpty { return "Send question" }
        return conversation.phase == .listening ? "Stop listening and ask" : "Start simulated listening"
    }
}

struct AssistantMessageRow: View {
    let message: AssistantMessage

    var body: some View {
        HStack {
            if message.role == .user { Spacer(minLength: 42) }

            Text(message.text)
                .font(.meetingDisplay(16, relativeTo: .body))
                .foregroundStyle(MeetingPalette.black)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(
                    message.role == .user ? MeetingPalette.brown : MeetingPalette.white.opacity(0.62),
                    in: RoundedRectangle(cornerRadius: 22)
                )
                .textSelection(.enabled)

            if message.role == .assistant { Spacer(minLength: 42) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(message.role == .user ? "You" : "Peach")
        .accessibilityValue(message.text)
    }
}

struct AssistantActivityIndicator: View {
    let phase: AssistantConversationPhase

    var body: some View {
        HStack(spacing: 12) {
            TimelineView(.animation(minimumInterval: 0.12)) { context in
                HStack(alignment: .center, spacing: 3) {
                    ForEach(0..<4, id: \.self) { index in
                        Capsule()
                            .fill(MeetingPalette.brown)
                            .frame(width: 3, height: barHeight(index: index, at: context.date))
                    }
                }
                .frame(width: 28, height: 26)
            }

            Text(activityText)
                .font(.meetingLabel(11))
                .tracking(1)
                .foregroundStyle(MeetingPalette.black.opacity(0.68))

            Spacer()
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 50)
        .background(MeetingPalette.white.opacity(0.62), in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .stroke(MeetingPalette.black.opacity(0.12), lineWidth: 1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(phase.accessibilityDescription)
    }

    private var activityText: String {
        switch phase {
        case .idle: "READY"
        case .listening: "LISTENING · TAP STOP TO ASK"
        case .thinking: "SEARCHING YOUR MEETINGS"
        case .speaking: "PEACH IS ANSWERING"
        }
    }

    private func barHeight(index: Int, at date: Date) -> CGFloat {
        guard phase != .idle else { return 5 }
        let tick = Int(date.timeIntervalSinceReferenceDate * 7)
        return CGFloat(7 + ((tick + index * 3) % 4) * 5)
    }
}

@MainActor
private func previewAssistant(
    messages: [AssistantMessage] = [],
    draft: String = "",
    phase: AssistantConversationPhase = .idle
) -> AssistantConversationViewModel {
    AssistantConversationViewModel(
        service: MockMeetingAssistantService(),
        meetings: MeetingMockData.recentMeetings,
        messages: messages,
        draft: draft,
        phase: phase,
        speakingDuration: .zero
    )
}

#Preview("Home Ask Peach Composer") {
    HomeAssistantComposer(
        conversation: previewAssistant(),
        showsRecordAction: true,
        openTyping: { },
        openListening: { },
        startRecording: { }
    )
    .padding()
    .background(MeetingPalette.beige)
}

#Preview("Home Ask Peach Active Recording Stack") {
    VStack {
        MockActiveRecordingPill(
            session: RecordingViewModel(accumulatedDuration: 72),
            open: { }
        )
        HomeAssistantComposer(
            conversation: previewAssistant(),
            showsRecordAction: false,
            openTyping: { },
            openListening: { },
            startRecording: { }
        )
    }
    .padding()
    .background(MeetingPalette.beige)
}

#Preview("Ask Peach Empty") {
    InteractiveAssistantOverlay(
        conversation: previewAssistant(),
        entryMode: .typing,
        dismiss: { }
    )
}

#Preview("Ask Peach Listening") {
    InteractiveAssistantOverlay(
        conversation: previewAssistant(phase: .listening),
        entryMode: .listening,
        dismiss: { }
    )
}

#Preview("Ask Peach Populated") {
    InteractiveAssistantOverlay(
        conversation: previewAssistant(messages: [
            AssistantMessage(role: .user, text: "What follow-ups are still open?"),
            AssistantMessage(role: .assistant, text: "I found two open follow-ups across your saved meetings.")
        ]),
        entryMode: .typing,
        dismiss: { }
    )
}

#Preview("Ask Peach Speaking") {
    InteractiveAssistantOverlay(
        conversation: previewAssistant(
            messages: [AssistantMessage(role: .assistant, text: "The local-first decision keeps capture private on-device.")],
            phase: .speaking
        ),
        entryMode: .typing,
        dismiss: { }
    )
}

#Preview("Ask Peach Keyboard") {
    InteractiveAssistantOverlay(
        conversation: previewAssistant(draft: "Summarize this week"),
        entryMode: .typing,
        dismiss: { }
    )
}

#Preview("Ask Peach Compact", traits: .fixedLayout(width: 320, height: 568)) {
    InteractiveAssistantOverlay(
        conversation: previewAssistant(),
        entryMode: .typing,
        dismiss: { }
    )
}

#Preview("Ask Peach Accessibility") {
    InteractiveAssistantOverlay(
        conversation: previewAssistant(),
        entryMode: .typing,
        dismiss: { }
    )
    .environment(\.dynamicTypeSize, .accessibility3)
}

#Preview("Assistant Message Row") {
    AssistantMessageRow(
        message: AssistantMessage(role: .assistant, text: "Your mock answer appears here.")
    )
    .padding()
    .background(MeetingPalette.beige)
}

#Preview("Assistant Activity Indicator") {
    AssistantActivityIndicator(phase: .thinking)
        .padding()
        .background(MeetingPalette.beige)
}
