import SwiftUI

struct MeetingAIStatusView: View {
    let meeting: Meeting
    let coordinator: MeetingAICoordinator?
    var openSetup: () -> Void = {}
    let reviewDraft: () -> Void

    @State private var readyGeneration: UUID?

    var body: some View {
        Group {
            if let ai = meeting.ai {
                let failed = ai.state == .failed || coordinator?.error != nil
                let showStatus = ai.state != .complete || failed || readyGeneration == ai.generation
                if showStatus || ai.pendingResult != nil {
                    statusCard(ai, showStatus: showStatus)
                }
            }
        }
        .onChange(of: meeting.ai?.state) { oldState, newState in
            // Only announce a completion observed on this screen, not old saved meetings.
            readyGeneration = oldState != .complete && newState == .complete ? meeting.ai?.generation : nil
        }
        .onChange(of: meeting.id) { readyGeneration = nil }
        .onChange(of: meeting.ai?.generation) { readyGeneration = nil }
        .task(id: readyGeneration) {
            guard let generation = readyGeneration else { return }
            do {
                try await Task.sleep(for: .seconds(3))
            } catch {
                return
            }
            guard !Task.isCancelled, readyGeneration == generation else { return }
            readyGeneration = nil
        }
        .onDisappear { readyGeneration = nil }
    }

    private func statusCard(_ ai: MeetingAI, showStatus: Bool) -> some View {
        let active = coordinator?.activeID == meeting.id
        let blocked = coordinator?.recording == true || coordinator?.foreground == false
        let failed = ai.state == .failed || coordinator?.error != nil
        return VStack(alignment: .leading, spacing: 12) {
            if showStatus {
                HStack(spacing: 10) {
                    if active && !failed && !blocked && ai.state != .cancelled && ai.state != .complete {
                        ProgressView().tint(MeetingPalette.darkBrown)
                    } else {
                        Image(systemName: failed ? "exclamationmark.triangle" : ai.state == .complete ? "checkmark.circle" : "pause.circle")
                    }
                    Text(status(ai, active: active, blocked: blocked, failed: failed)).font(.headline)
                }
                .accessibilityElement(children: .combine)
            }
            if failed {
                Text(coordinator?.error ?? ai.error ?? "Processing could not finish. Please retry.").font(.callout)
                if !meeting.transcript.isEmpty { Text("Your transcript is saved.").font(.caption) }
                Button("Retry processing", systemImage: "arrow.clockwise", action: retry)
                    .disabled(coordinator == nil)
            } else if ai.state == .paused && !active {
                Button("Resume processing", systemImage: "play.fill", action: retry)
                    .disabled(coordinator == nil || blocked)
            } else if ai.state == .cancelled {
                Button("Process again", systemImage: "arrow.clockwise", action: retry)
                    .disabled(coordinator == nil)
            }
            if !failed && ![.complete, .cancelled].contains(ai.state) {
                if coordinator?.installer.allReady == false {
                    Button("Finish AI setup", systemImage: "arrow.down.circle", action: openSetup).font(.callout)
                }
                Button("Cancel processing", systemImage: "xmark") { coordinator?.cancel(meeting.id) }
                    .disabled(coordinator == nil)
            }
            if ai.pendingResult != nil { Button("New AI draft available", systemImage: "doc.text") { reviewDraft() } }
        }
        .tint(MeetingPalette.darkBrown)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(MeetingPalette.brown.opacity(0.15), in: RoundedRectangle(cornerRadius: 16))
    }

    private func retry() {
        if coordinator?.installer.allReady == true { coordinator?.retry(meeting.id) }
        else { openSetup() }
    }

    private func status(_ ai: MeetingAI, active: Bool, blocked: Bool, failed: Bool) -> String {
        if failed { return "Processing failed" }
        if ai.state == .complete { return "Meeting ready" }
        if ai.state == .cancelled { return "Processing cancelled" }
        if blocked { return "Processing paused" }
        if coordinator?.installer.allReady == false { return "Waiting for AI setup" }
        if active {
            switch ai.state {
            case .transcribing: return "Transcribing"
            case .diarizing: return "Identifying speakers"
            case .generating: return "Writing summary"
            default: return "Preparing audio"
            }
        }
        return ai.state == .paused ? "Processing paused" : "Queued for processing"
    }
}
