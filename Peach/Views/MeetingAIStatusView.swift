import SwiftUI

struct MeetingAIStatusView: View {
    let meeting: Meeting
    let coordinator: MeetingAICoordinator?
    let reviewDraft: () -> Void

    var body: some View {
        if let ai = meeting.ai {
            let active = coordinator?.activeID == meeting.id
            let blocked = coordinator?.recording == true || coordinator?.foreground == false
            let failed = ai.state == .failed || coordinator?.error != nil
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    if active && !failed && !blocked && ai.state != .cancelled && ai.state != .complete {
                        ProgressView().tint(MeetingPalette.darkBrown)
                    } else {
                        Image(systemName: failed ? "exclamationmark.triangle" : ai.state == .complete ? "checkmark.circle" : "pause.circle")
                    }
                    Text(status(ai, active: active, blocked: blocked, failed: failed)).font(.headline)
                }
                .accessibilityElement(children: .combine)
                if failed {
                    Text(coordinator?.error ?? ai.error ?? "Processing could not finish. Please retry.").font(.callout)
                    if !meeting.transcript.isEmpty { Text("Your transcript is saved.").font(.caption) }
                    Button("Retry processing", systemImage: "arrow.clockwise") { coordinator?.retry(meeting.id) }
                        .disabled(coordinator == nil)
                } else if ai.state == .paused && !active {
                    Button("Resume processing", systemImage: "play.fill") { coordinator?.retry(meeting.id) }
                        .disabled(coordinator == nil || blocked)
                } else if ai.state == .cancelled {
                    Button("Process again", systemImage: "arrow.clockwise") { coordinator?.retry(meeting.id) }
                        .disabled(coordinator == nil)
                } else if ai.state == .complete {
                    Button("Regenerate meeting", systemImage: "arrow.clockwise") { coordinator?.retry(meeting.id) }
                        .disabled(coordinator == nil)
                }
                if !failed && ![.complete, .cancelled].contains(ai.state) {
                    if coordinator?.installer.allReady == false {
                        Text("Prepare offline AI in Settings to continue.").font(.callout)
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
