import SwiftUI

struct RecentlyDeletedView: View {
    @Environment(\.dismiss) private var dismiss
    let meetings: [Meeting]
    let deletedDates: [UUID: Date]
    let restore: (UUID) -> Void
    let permanentlyDelete: (UUID) -> Void
    @State private var deletionTarget: Meeting?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                ScreenIconBar { dismiss() }
                Text("Recently Deleted").font(.meetingDisplay(39)).fontWeight(.medium).tracking(-1.2)
                Text("Deleted meetings are kept for 30 days. Restore one to return it to its original folder, or to Your meetings if that folder no longer exists.")
                    .font(.meetingDisplay(17, relativeTo: .body))
                    .foregroundStyle(.secondary)

                if meetings.isEmpty {
                    ContentUnavailableView(
                        "No deleted meetings",
                        systemImage: "trash",
                        description: Text("Meetings you delete will appear here for recovery.")
                    )
                } else {
                    LazyVStack(spacing: 16) {
                        ForEach(meetings) { meeting in
                            meetingRow(meeting)
                        }
                    }
                }
            }
            .padding(20)
        }
        .background(MeetingPalette.beige.ignoresSafeArea())
        .foregroundStyle(MeetingPalette.black)
        .tint(MeetingPalette.darkBrown)
        .toolbar(.hidden, for: .navigationBar)
        .confirmationDialog("Permanently delete this meeting?", isPresented: Binding(
            get: { deletionTarget != nil },
            set: { if !$0 { deletionTarget = nil } }
        ), titleVisibility: .visible) {
            if let deletionTarget {
                Button("Delete permanently", role: .destructive) {
                    permanentlyDelete(deletionTarget.id)
                    self.deletionTarget = nil
                }
            }
            Button("Cancel", role: .cancel) { deletionTarget = nil }
        } message: {
            Text("“\(deletionTarget?.title ?? "This meeting")” and its recording, notes, and attachments will be removed permanently. This cannot be undone.")
        }
    }

    private func meetingRow(_ meeting: Meeting) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(meeting.title)
                .font(.meetingDisplay(23, relativeTo: .title3))
                .fontWeight(.medium)
                .fixedSize(horizontal: false, vertical: true)
            if let deletedAt = deletedDates[meeting.id] {
                let expiration = deletedAt.addingTimeInterval(30 * 24 * 60 * 60)
                Text("Available to restore until \(expiration.formatted(date: .abbreviated, time: .omitted))")
                    .font(.meetingDisplay(14, relativeTo: .caption))
                    .foregroundStyle(.secondary)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 20) {
                    restoreButton(meeting)
                    deleteButton(meeting)
                }
                VStack(alignment: .leading, spacing: 12) {
                    restoreButton(meeting)
                    deleteButton(meeting)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(MeetingPalette.beige, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(MeetingPalette.black, lineWidth: 1))
    }

    private func restoreButton(_ meeting: Meeting) -> some View {
        Button { restore(meeting.id) } label: {
            Label("Restore", systemImage: "arrow.uturn.backward")
                .fontWeight(.medium)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(MeetingPalette.brown, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Restore \(meeting.title)")
    }

    private func deleteButton(_ meeting: Meeting) -> some View {
        Button { deletionTarget = meeting } label: {
            Text("Delete permanently")
                .underline()
                .padding(.vertical, 12)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Permanently delete \(meeting.title)")
    }
}

#Preview("Recently Deleted") {
    NavigationStack {
        RecentlyDeletedView(meetings: [], deletedDates: [:], restore: { _ in }, permanentlyDelete: { _ in })
    }
}
