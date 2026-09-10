import Observation
import SwiftUI

struct MockActiveRecordingPill: View {
    @Bindable var session: RecordingViewModel
    let open: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Button(action: open) {
                HStack(spacing: 12) {
                    RecordingActivitySymbol(isPaused: session.isPaused, meter: session.meter)
                        .font(.body.bold())
                        .frame(width: 42, height: 42)
                        .background(MeetingPalette.brown, in: Circle())
                        .foregroundStyle(MeetingPalette.black)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.isPaused ? "Recording paused" : "Recording in progress")
                            .font(.meetingLabel(10))
                            .bold()
                            .tracking(0.8)
                        Text(displayTitle)
                            .font(.meetingDisplay(16, relativeTo: .body))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    Text(mockRecordingTime(session.elapsed(at: context.date)))
                        .font(.meetingDisplay(17, relativeTo: .body))
                        .monospacedDigit()
                }
                .padding(10)
                .foregroundStyle(MeetingPalette.white)
                .background(MeetingPalette.black, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(session.isPaused ? "Paused meeting recording" : "Active meeting recording")
            .accessibilityValue(mockRecordingTime(session.elapsed(at: context.date)))
            .accessibilityHint("Reopens the recording workspace")
        }
    }

    private var displayTitle: String {
        let trimmedTitle = session.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedTitle.isEmpty ? "Untitled meeting" : trimmedTitle
    }
}

struct InteractiveRecordingScreen: View {
    @Bindable var session: RecordingViewModel
    @State private var showAttachments = false
    @State private var confirmDiscard = false

    let minimize: () -> Void
    let finish: (RecordingViewModel) -> Void
    var discard: () -> Void = { }
    var importFile: (URL) async -> String? = { _ in "Unavailable in preview." }

    var body: some View {
        VStack(spacing: 0) {
                RecordingTopBar(
                    minimize: minimize,
                    addAttachment: { showAttachments = true },
                    discard: { confirmDiscard = true }
                )
                .padding(.horizontal, 18)
                .padding(.top, 16)

                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        TextField("Untitled meeting", text: $session.title, axis: .vertical)
                            .font(.meetingDisplay(32, relativeTo: .largeTitle))
                            .fontWeight(.medium)
                            .tracking(-0.8)
                            .lineLimit(1...3)
                            .textInputAutocapitalization(.sentences)
                            .submitLabel(.next)
                            .accessibilityLabel("Meeting title")

                        RecordingMetadataRow(startedAt: session.startedAt)

                        if session.attachments.isEmpty == false {
                            ScrollView(.horizontal) {
                                HStack(spacing: 10) {
                                    ForEach(session.attachments) { attachment in
                                        MockSelectedAttachmentCard(
                                            attachment: attachment,
                                            remove: { session.removeAttachment(attachment.id) }
                                        )
                                    }
                                }
                            }
                            .scrollIndicators(.hidden)
                            .accessibilityLabel("Selected attachments")
                        }

                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        if session.elapsed(at: context.date) >= 3300 {
                            Text("One-hour limit: recording stops and saves at 60 minutes.")
                                .font(.callout).foregroundStyle(MeetingPalette.darkBrown)
                        }
                    }
                    if let error = session.errorMessage {
                            Text(error).foregroundStyle(MeetingPalette.darkBrown)
                            if session.needsSaveRetry {
                                Button("Retry save", systemImage: "arrow.clockwise") { session.checkpoint() }
                            } else {
                                Button("Resume recording", systemImage: "mic") { session.resume() }
                                    .disabled(session.isStarting)
                            }
                        }
                        RecordingNotesEditor(text: $session.notes)
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 30)
                    .padding(.bottom, 32)
                }
                .scrollDismissesKeyboard(.interactively)
        }
        .background(MeetingPalette.beige.ignoresSafeArea())
        .foregroundStyle(MeetingPalette.black)
        .tint(MeetingPalette.black)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            MockRecordingControlBar(
                session: session,
                requestFinish: { finish(session) }
            )
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 10)
        }
        .sheet(isPresented: $showAttachments) {
            LocalAttachmentPicker(importFile: importFile)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(32)
                .presentationBackground(MeetingPalette.beige)
        }
        .confirmationDialog("Discard this recording and its notes?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard recording", role: .destructive, action: discard)
            Button("Keep recording", role: .cancel) { }
        }
        .onDisappear { session.checkpoint() }
        .toolbar(.hidden, for: .navigationBar)
    }
}

struct RecordingTopBar: View {
    let minimize: () -> Void
    let addAttachment: () -> Void
    var discard: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 10) {
            GlassIconButton(
                title: "Minimize recording",
                systemImage: "chevron.down",
                action: minimize
            )

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                GlassIconButton(title: "Add attachment", systemImage: "paperclip", action: addAttachment)
                if let discard {
                    Menu {
                        Button("Discard recording", systemImage: "trash", role: .destructive, action: discard)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.title3.weight(.semibold))
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("Recording actions")
                }
            }
            .foregroundStyle(MeetingPalette.black)
        }
    }

}

struct RecordingMetadataRow: View {
    let startedAt: Date

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                metadataItems
            }
        }
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var metadataItems: some View {
        Label {
            Text(startedAt.formatted(.dateTime.month(.abbreviated).day().hour().minute()))
        } icon: {
            Image(systemName: "calendar")
        }
        .meetingMetadataCapsule()

    }
}

private extension View {
    func meetingMetadataCapsule() -> some View {
        font(.meetingLabel(10))
            .fontWeight(.bold)
            .tracking(0.45)
            .padding(.horizontal, 13)
            .frame(minHeight: 44)
            .background(MeetingPalette.white.opacity(0.56), in: Capsule())
    }
}

struct RecordingNotesEditor: View {
    @Binding var text: String

    var body: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $text)
                .font(.meetingDisplay(20, relativeTo: .body))
                .lineSpacing(6)
                .scrollContentBackground(.hidden)
                .padding(.horizontal, -5)
                .padding(.vertical, -8)
                .accessibilityLabel("Meeting notes")

            Text("Write notes here…")
                .font(.meetingDisplay(20, relativeTo: .body))
                .foregroundStyle(MeetingPalette.black.opacity(0.42))
                .opacity(text.isEmpty ? 1 : 0)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, minHeight: 320, alignment: .topLeading)
    }
}

struct MockSelectedAttachmentCard: View {
    let attachment: MeetingAttachment
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: attachment.symbol)
                .font(.body.bold())
                .frame(width: 34, height: 34)
                .background(MeetingPalette.black, in: Circle())
                .foregroundStyle(MeetingPalette.brown)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(attachment.name)
                    .font(.meetingDisplay(14, relativeTo: .body))
                    .fontWeight(.medium)
                    .lineLimit(1)
                Text(attachment.kind)
                    .font(.meetingLabel(8))
                    .tracking(0.6)
                    .lineLimit(1)
            }

            Button("Remove \(attachment.name)", systemImage: "xmark", action: remove)
                .labelStyle(.iconOnly)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .padding(.leading, 8)
        .padding(.trailing, 4)
        .frame(minHeight: 52)
        .background(MeetingPalette.white.opacity(0.66), in: Capsule())
        .overlay {
            Capsule().stroke(MeetingPalette.black.opacity(0.12), lineWidth: 1)
        }
    }
}

struct InteractiveMockAttachmentSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var session: RecordingViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("MOCK ATTACHMENTS")
                        .font(.meetingLabel(10))
                        .bold()
                        .tracking(1.4)
                    Text("Add context")
                        .font(.meetingDisplay(34))
                }
                Spacer()
                Button("Done", action: dismiss.callAsFunction)
                    .font(.meetingDisplay(16, relativeTo: .body))
                    .bold()
                    .padding(.horizontal, 18)
                    .frame(minHeight: 44)
                    .background(MeetingPalette.black, in: Capsule())
                    .foregroundStyle(MeetingPalette.white)
            }

            VStack(spacing: 10) {
                ForEach(MeetingMockData.attachments.prefix(3)) { attachment in
                    let selected = session.attachments.contains { $0.id == attachment.id }
                    Button {
                        session.toggleAttachment(attachment)
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: attachment.symbol)
                                .font(.title3)
                                .frame(width: 48, height: 48)
                                .background(MeetingPalette.black, in: RoundedRectangle(cornerRadius: 16))
                                .foregroundStyle(MeetingPalette.brown)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(attachment.name)
                                    .font(.meetingDisplay(18, relativeTo: .body))
                                Text(attachment.kind)
                                    .font(.meetingLabel(9))
                                    .tracking(0.8)
                            }
                            Spacer()
                            Image(systemName: selected ? "checkmark.circle.fill" : "plus.circle")
                                .font(.title3)
                        }
                        .padding(14)
                        .foregroundStyle(MeetingPalette.black)
                        .background(
                            selected ? MeetingPalette.brown : MeetingPalette.white,
                            in: RoundedRectangle(cornerRadius: 22)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(selected ? "Remove" : "Add") \(attachment.name)")
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .foregroundStyle(MeetingPalette.black)
    }
}

struct MockRecordingControlBar: View {
    @Bindable var session: RecordingViewModel
    let requestFinish: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: 10) {
                Button(
                    session.isPaused ? "Resume recording" : "Pause recording",
                    systemImage: session.isPaused ? "play.fill" : "pause.fill"
                ) {
                    session.togglePause()
                }
                .labelStyle(.iconOnly)
                .disabled(session.isStarting)
                .font(.body.bold())
                .frame(width: 50, height: 50)
                .background(MeetingPalette.black, in: Circle())
                .foregroundStyle(MeetingPalette.white)

                HStack(spacing: 10) {
                    RecordingActivitySymbol(isPaused: session.isPaused, meter: session.meter)
                        .frame(width: 24, height: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.isPaused ? "Recording paused" : "Recording")
                            .font(.caption2)

                    Text(mockRecordingTime(session.elapsed(at: context.date)))
                        .font(.meetingDisplay(17, relativeTo: .body))
                        .fontWeight(.medium)
                        .monospacedDigit()
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(session.isPaused ? "Recording paused" : "Recording elapsed time")
                .accessibilityValue(mockRecordingTime(session.elapsed(at: context.date)))

                Spacer(minLength: 2)

                Button("Finish", action: requestFinish)
                    .font(.meetingDisplay(16, relativeTo: .body))
                    .fontWeight(.bold)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 50)
                    .background(MeetingPalette.beige, in: Capsule())
                    .foregroundStyle(MeetingPalette.black)
            }
            .padding(8)
            .foregroundStyle(MeetingPalette.black)
            .background(MeetingPalette.brown, in: Capsule())
            .overlay {
                Capsule().stroke(MeetingPalette.black.opacity(0.12), lineWidth: 1)
            }
        }
    }
}

struct InteractiveMissingRecordingScreen: View {
    let returnHome: () -> Void

    var body: some View {
        MeetingCanvas(background: MeetingPalette.black, foreground: MeetingPalette.white) {
            VStack(alignment: .leading, spacing: 20) {
                EditorialHeader(eyebrow: "RECORDING ENDED", title: "Nothing is\nrecording now.")
                Button("Return Home", action: returnHome)
                    .font(.meetingDisplay(18, relativeTo: .body))
                    .padding(17)
                    .frame(maxWidth: .infinity)
                    .background(MeetingPalette.brown, in: RoundedRectangle(cornerRadius: 22))
                    .foregroundStyle(MeetingPalette.black)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

struct MockProcessingBanner: View {
    let phase: MeetingProcessingPhase

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: phase == .complete ? "checkmark" : "sparkles")
                    .font(.body.bold())
                    .frame(width: 42, height: 42)
                    .background(MeetingPalette.brown, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(phase.title)
                        .font(.meetingDisplay(19, relativeTo: .headline))
                        .bold()
                    Text(phase == .complete ? "READY" : "STEP \(phase.step) OF 3")
                        .font(.meetingLabel(9))
                        .tracking(1)
                }
            }

            Text(phase.detail)
                .font(.meetingDisplay(16, relativeTo: .body))
                .foregroundStyle(MeetingPalette.beige)

            HStack(spacing: 6) {
                ForEach(1...3, id: \.self) { step in
                    Capsule()
                        .fill(step <= min(phase.step, 3) ? MeetingPalette.brown : MeetingPalette.inkSoft)
                        .frame(height: 6)
                }
            }
            .accessibilityHidden(true)
        }
        .padding(18)
        .background(MeetingPalette.black, in: RoundedRectangle(cornerRadius: 24))
        .foregroundStyle(MeetingPalette.white)
        .accessibilityElement(children: .combine)
    }
}

struct MockProcessingPlaceholder: View {
    let label: String

    var body: some View {
        HStack(spacing: 12) {
            ProgressView()
                .tint(MeetingPalette.darkBrown)
            Text(label)
                .font(.meetingDisplay(17, relativeTo: .body))
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(MeetingPalette.white.opacity(0.58), in: RoundedRectangle(cornerRadius: 20))
    }
}

#Preview("Active Recording Pill", traits: .sizeThatFitsLayout) {
    MockActiveRecordingPill(
        session: RecordingViewModel(accumulatedDuration: 72, startsPaused: true),
        open: { }
    )
    .padding()
    .background(MeetingPalette.beige)
}

#Preview("Recording — Active") {
    NavigationStack {
        InteractiveRecordingScreen(
            session: RecordingViewModel(
                notes: "Keep the capture flow quiet and make the next action obvious.",
                accumulatedDuration: 83
            ),
            minimize: { },
            finish: { _ in }
        )
    }
}

#Preview("Recording — Paused") {
    NavigationStack {
        InteractiveRecordingScreen(
            session: RecordingViewModel(
                title: "Weekly product critique",
                notes: "Review the revised recording flow.",
                accumulatedDuration: 612,
                startsPaused: true
            ),
            minimize: { },
            finish: { _ in }
        )
    }
}

#Preview("Recording — Attachments") {
    NavigationStack {
        InteractiveRecordingScreen(
            session: RecordingViewModel(
                title: "Local-first roadmap",
                attachments: Array(MeetingMockData.attachments.prefix(3)),
                accumulatedDuration: 146,
                startsPaused: true
            ),
            minimize: { },
            finish: { _ in }
        )
    }
}

#Preview("Recording — Compact", traits: .fixedLayout(width: 320, height: 568)) {
    NavigationStack {
        InteractiveRecordingScreen(
            session: RecordingViewModel(accumulatedDuration: 32),
            minimize: { },
            finish: { _ in }
        )
    }
}

#Preview("Recording — Keyboard Height", traits: .fixedLayout(width: 390, height: 520)) {
    NavigationStack {
        InteractiveRecordingScreen(
            session: RecordingViewModel(
                title: "Design sync",
                notes: "The keyboard-safe controls remain pinned above the writing area.",
                accumulatedDuration: 98
            ),
            minimize: { },
            finish: { _ in }
        )
    }
}

#Preview("Recording — Accessibility Text") {
    NavigationStack {
        InteractiveRecordingScreen(
            session: RecordingViewModel(
                title: "Accessible recording workspace",
                attachments: Array(MeetingMockData.attachments.prefix(1)),
                accumulatedDuration: 221,
                startsPaused: true
            ),
            minimize: { },
            finish: { _ in }
        )
    }
    .environment(\.dynamicTypeSize, .accessibility3)
}

#Preview("Recording Top Bar", traits: .sizeThatFitsLayout) {
    RecordingTopBar(
        minimize: { },
        addAttachment: { }
    )
    .padding()
    .background(MeetingPalette.beige)
}

#Preview("Recording Metadata", traits: .sizeThatFitsLayout) {
    RecordingMetadataRow(startedAt: .now)
        .padding()
        .background(MeetingPalette.beige)
}

#Preview("Recording Notes Editor", traits: .fixedLayout(width: 390, height: 380)) {
    RecordingNotesEditor(text: .constant(""))
        .padding()
        .background(MeetingPalette.beige)
}

#Preview("Selected Attachment Chip", traits: .sizeThatFitsLayout) {
    MockSelectedAttachmentCard(attachment: MeetingMockData.attachments[0], remove: { })
        .padding()
        .background(MeetingPalette.beige)
}

#Preview("Mock Attachment Sheet") {
    InteractiveMockAttachmentSheet(
        session: RecordingViewModel(
            attachments: Array(MeetingMockData.attachments.prefix(1)),
            startsPaused: true
        )
    )
    .background(MeetingPalette.beige)
}

#Preview("Recording Control Bar", traits: .sizeThatFitsLayout) {
    MockRecordingControlBar(
        session: RecordingViewModel(accumulatedDuration: 147, startsPaused: true),
        requestFinish: { }
    )
    .padding()
    .background(MeetingPalette.beige)
}

#Preview("Missing Recording") {
    NavigationStack {
        InteractiveMissingRecordingScreen(returnHome: { })
    }
}

#Preview("Processing Banner", traits: .sizeThatFitsLayout) {
    MockProcessingBanner(phase: .summarizing)
        .padding()
        .background(MeetingPalette.beige)
}

#Preview("Processing Placeholder", traits: .sizeThatFitsLayout) {
    MockProcessingPlaceholder(label: "Preparing your summary…")
        .padding()
        .background(MeetingPalette.beige)
}

/// Bars show recent microphone levels; the surrounding label communicates session status.
struct RecordingActivitySymbol: View {
    let isPaused: Bool
    let meter: RecordingMeter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var observerID = UUID()
    private var shouldSample: Bool { !isPaused && !reduceMotion && scenePhase == .active }

    var body: some View {
        Group {
            if isPaused {
                Image(systemName: "pause.fill")
            } else if reduceMotion {
                Image(systemName: "waveform")
            } else {
                HStack(alignment: .center, spacing: 2) {
                    ForEach(0..<5) { index in
                        Capsule().frame(width: 2.5, height: 2 + 18 * meter.levels[index])
                    }
                }
                .frame(width: 21, height: 20)
                .animation(.linear(duration: 0.05), value: meter.levels)
                .accessibilityIdentifier("recording-level-bars")
            }
        }
        .accessibilityHidden(true)
        .onAppear { meter.setVisible(observerID, shouldSample) }
        .onChange(of: shouldSample) { meter.setVisible(observerID, shouldSample) }
        .onDisappear { meter.setVisible(observerID, false) }
    }
}
