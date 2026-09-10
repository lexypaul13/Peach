import SwiftUI

/// Reopens the same recording from Home or a pushed library screen.
struct CompactRecordingStrip: View {
    let session: RecordingViewModel
    let open: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Button(action: open) {
                HStack(spacing: 10) {
                    RecordingActivitySymbol(isPaused: session.isPaused, meter: session.meter)
                        .foregroundStyle(MeetingPalette.black.opacity(0.75))
                    Text(session.libraryTitle)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if session.isPaused {
                        Text("Paused").foregroundStyle(MeetingPalette.black.opacity(0.75))
                    }
                    Text(mockRecordingTime(session.elapsed(at: context.date)))
                        .monospacedDigit()
                    Image(systemName: "chevron.up")
                        .font(.caption.weight(.semibold))
                }
                .font(.meetingDisplay(14, relativeTo: .subheadline))
                .padding(.horizontal, 20)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(MeetingPalette.black)
            .accessibilityLabel(session.isPaused ? "Paused meeting recording" : "Active meeting recording")
            .accessibilityValue("\(session.libraryTitle), \(mockRecordingTime(session.elapsed(at: context.date)))")
            .accessibilityHint("Reopens the recording workspace")
        }
        .background(MeetingPalette.brown.ignoresSafeArea(edges: .bottom))
    }
}

/// The recoverable draft stays separate from saved meetings and AI processing.
struct RecordingDraftRow: View {
    let session: RecordingViewModel
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("DRAFT").font(.meetingLabel()).tracking(1.4)
                    Spacer()
                    RecordingActivitySymbol(isPaused: session.isPaused, meter: session.meter)
                }
                Text(session.libraryTitle)
                    .font(.meetingDisplay(25, relativeTo: .title2))
                    .fontWeight(.medium)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text(session.startedAt, format: .dateTime.month(.abbreviated).day().hour().minute())
                    Text("·")
                    Text(session.isPaused ? "Paused" : "Recording")
                }
                .font(.meetingDisplay(14, relativeTo: .subheadline))
                .foregroundStyle(MeetingPalette.black.opacity(0.65))
            }
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(MeetingPalette.black)
        .accessibilityIdentifier("recording-draft")
    }
}

private extension RecordingViewModel {
    var libraryTitle: String {
        let value = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? "Untitled meeting" : value
    }
}
