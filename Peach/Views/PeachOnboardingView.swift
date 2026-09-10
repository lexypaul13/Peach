import SwiftUI

extension EnvironmentValues {
    @Entry var onboardingStaticPreviews = false
}

struct PeachOnboardingView: View {
    @Bindable var store: OnboardingStore
    let installer: AIModelInstaller?
    var initializationError: String?
    var retryInitialization: () -> Void = {}
    var microphoneService: any MicrophonePermissionServing = LiveMicrophonePermission()

    var body: some View {
        if store.step < 3 {
            PeachIntroductionView(page: store.step, next: store.next, back: store.back)
        } else {
            AISetupScreen(installer: installer, initializationError: initializationError,
                retryInitialization: retryInitialization,
                complete: { store.complete(aiReady: installer?.canContinue == true) }, back: store.back,
                microphoneService: microphoneService)
        }
    }
}

struct AboutPeachView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0
    var body: some View {
        PeachIntroductionView(page: page, replay: true,
            next: { if page == 2 { dismiss() } else { page += 1 } },
            back: { page = max(0, page - 1) }, close: { dismiss() })
    }
}

private struct PeachIntroductionView: View {
    let page: Int
    var replay = false
    let next: () -> Void
    let back: () -> Void
    var close: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.onboardingStaticPreviews) private var staticPreviews
    private let titles = ["Stay in the conversation.", "Make sense of every meeting.", "Ask Peach. Keep it private."]
    private let descriptions = ["Record your meetings and capture what was said.",
        "Turn recordings into transcripts and detailed summaries.",
        "Find answers in your saved meetings. Processing happens on your device."]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if page > 0 { GlassIconButton(title: "Back", systemImage: "chevron.left", action: back) }
                else { Color.clear.frame(width: 44, height: 44) }
                Spacer()
                Text("PEACH").font(.meetingLabel()).tracking(3)
                Spacer()
                if let close { GlassIconButton(title: "Close introduction", systemImage: "xmark", action: close) }
                else { Color.clear.frame(width: 44, height: 44) }
            }.padding(.horizontal, 20).padding(.top, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    OnboardingFeaturePreview(page: page)
                        .id(page)
                        .padding(.vertical, 12)
                    VStack(alignment: .leading, spacing: 16) {
                        Text(titles[page]).font(.meetingDisplay(42)).fontWeight(.medium).tracking(-1.4)
                            .accessibilityAddTraits(.isHeader)
                        Text(descriptions[page]).font(.meetingDisplay(19, relativeTo: .body)).lineSpacing(4)
                    }
                }
                .padding(.horizontal, 24).padding(.bottom, 24)
                .frame(maxWidth: 580)
                .frame(maxWidth: .infinity)
                .id(page)
                .transition(.opacity)
            }
            .animation(reduceMotion || staticPreviews ? nil : .easeInOut(duration: 0.25), value: page)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 20) {
                HStack(spacing: 8) {
                    ForEach(0..<3) { index in
                        Capsule().fill(index == page ? MeetingPalette.darkBrown : MeetingPalette.brown.opacity(0.35))
                            .frame(width: index == page ? 24 : 7, height: 7)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Introduction, page \(page + 1) of 3")
                OnboardingPrimaryButton(title: page == 2 ? (replay ? "Done" : "Prepare offline AI") : "Next", action: next)
                    .accessibilityIdentifier("onboarding-next")
            }
            .padding(24).background(MeetingPalette.beige)
        }
        .background(MeetingPalette.beige).foregroundStyle(MeetingPalette.black)
    }
}

/// Illustration only: no recorder, user content, inference or installation dependencies.
private struct OnboardingFeaturePreview: View {
    let page: Int
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.onboardingStaticPreviews) private var staticPreviews
    @State private var beat = 0
    @State private var reveal = 0
    private var animate: Bool { scenePhase == .active && !reduceMotion && !staticPreviews }
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Image(systemName: page == 0 ? "waveform" : page == 1 ? "doc.text" : "sparkles")
                Text(page == 0 ? "RECORDING" : page == 1 ? "YOUR MEETING" : "ASK PEACH").tracking(1.5)
                Spacer()
                Image(systemName: "ellipsis")
            }.font(.system(size: 12, weight: .medium))
            Rectangle().frame(height: 1).opacity(0.4)
            if page == 0 {
                Text("Monday catch-up").font(.system(size: 25, weight: .medium))
                HStack(alignment: .center, spacing: 6) {
                    ForEach(0..<17) { index in
                        Capsule().fill(MeetingPalette.darkBrown)
                            .frame(width: 5, height: CGFloat(12 + ((index * 13 + beat * 7) % 45)))
                    }
                }.frame(maxWidth: .infinity, minHeight: 80)
                HStack { Text("Recording in progress"); Spacer(); Text("00:24").monospacedDigit() }
                    .font(.system(size: 13))
            } else if page == 1 {
                Text(reveal < 2 ? "Transcript" : "Summary").font(.system(size: 25, weight: .medium))
                Text(reveal < 2 ? "Alex · 00:12\nLet’s test the new design this week and review it on Friday."
                     : "The team will test the new design this week, then review the feedback on Friday.")
                    .font(.system(size: 18)).lineSpacing(6).frame(minHeight: 130, alignment: .topLeading)
                Label(reveal < 2 ? "A conversation, captured" : "The important details, together", systemImage: "checkmark.circle")
                    .font(.system(size: 12))
            } else {
                Text("What did we agree on?").font(.system(size: 17)).padding(14)
                    .background(MeetingPalette.brown.opacity(0.25), in: RoundedRectangle(cornerRadius: 20))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                Text("Test the design this week and review it on Friday.")
                    .font(.system(size: 18)).lineSpacing(5).opacity(reveal >= 1 ? 1 : 0)
                Label("Monday catch-up · 00:12", systemImage: "text.quote")
                    .font(.system(size: 12)).opacity(reveal >= 2 ? 1 : 0)
            }
        }
        .padding(24).frame(maxWidth: .infinity, minHeight: 300, alignment: .topLeading)
        .background(MeetingPalette.brown.opacity(0.12), in: RoundedRectangle(cornerRadius: 30))
        .overlay(RoundedRectangle(cornerRadius: 30).stroke(MeetingPalette.darkBrown.opacity(0.25), lineWidth: 1))
        .accessibilityHidden(true)
        .task(id: animate) {
            guard animate else { reveal = 2; beat = 0; return }
            reveal = 0
            do {
                for step in 1...2 {
                    try await Task.sleep(for: .milliseconds(700))
                    withAnimation(.easeInOut(duration: 0.35)) { reveal = step }
                }
                if page == 0 {
                    while !Task.isCancelled {
                        withAnimation(.easeInOut(duration: 0.5)) { beat += 1 }
                        try await Task.sleep(for: .milliseconds(600))
                    }
                }
            } catch { }
        }
    }
}

struct OnboardingPrimaryButton: View {
    let title: String
    var disabled = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.meetingDisplay(18, relativeTo: .headline)).fontWeight(.medium)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20).padding(.vertical, 16)
                .frame(maxWidth: .infinity, minHeight: 56)
                .foregroundStyle(disabled ? MeetingPalette.black.opacity(0.5) : MeetingPalette.beige)
                .background(disabled ? MeetingPalette.brown.opacity(0.25) : MeetingPalette.darkBrown, in: Capsule())
        }.buttonStyle(.plain).disabled(disabled)
    }
}
