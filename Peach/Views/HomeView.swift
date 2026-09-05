import SwiftUI

struct InteractiveHomeScreen: View {
    let meetings: [Meeting]
    let folders: [MeetingFolder]
    let recentlyDeleted: [Meeting]
    let openMeeting: (UUID) -> Void
    let togglePin: (UUID) -> Void
    let delete: (UUID) -> Void
    let move: (UUID, UUID) -> Void
    var openRecentlyDeleted: () -> Void = { }

    private var pinnedMeetings: [Meeting] { meetings.filter(\.isPinned) }

    var body: some View {
        List {
            homeHeader
                .interactiveRow(background: MeetingPalette.beige)
            normalHome
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(MeetingPalette.beige)
        .toolbar(.hidden, for: .navigationBar)
    }

    private var homeHeader: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 5) {
                Text("MONDAY · LOCAL NOTES").font(.meetingLabel()).tracking(1.5)
                Text("Your meetings")
                    .font(.meetingDisplay(45)).fontWeight(.medium).tracking(-1.5)
            }

        }
    }

    @ViewBuilder
    private var normalHome: some View {
        if meetings.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                RuleSectionHeader(index: "01", title: "No meetings yet")
                Text("Use the plus button below to start a mock meeting. Its transcript will appear here when you finish.")
                    .font(.meetingDisplay(25, relativeTo: .title2))
            }
            .interactiveRow(background: MeetingPalette.beige)
        } else {
            if !pinnedMeetings.isEmpty {
                RuleSectionHeader(index: "01", title: "Pinned", detail: "\(pinnedMeetings.count) NOTES")
                    .interactiveRow(background: MeetingPalette.beige)
                ForEach(pinnedMeetings) { meetingRow($0, background: MeetingPalette.beige) }
            }
            RuleSectionHeader(index: pinnedMeetings.isEmpty ? "01" : "02", title: "Recent meetings", detail: "\(meetings.count) SAVED")
                .interactiveRow(background: MeetingPalette.beige)
            ForEach(meetings) { meetingRow($0, background: MeetingPalette.beige) }
        }

        Button(action: openRecentlyDeleted) {
            HStack(spacing: 12) {
                Image(systemName: "trash")
                    .accessibilityHidden(true)
                Text("Recently Deleted")
                    .font(.meetingDisplay(17, relativeTo: .body))
                Spacer()
                Text("\(recentlyDeleted.count)")
                    .monospacedDigit()
                Image(systemName: "chevron.right")
                    .accessibilityHidden(true)
            }
            .foregroundStyle(MeetingPalette.black)
            .padding(.vertical, 14)
        }
        .buttonStyle(.plain)
        .interactiveRow(background: MeetingPalette.beige)
    }

    private func meetingRow(_ meeting: Meeting, background: Color) -> some View {
        Button { openMeeting(meeting.id) } label: { MeetingRow(meeting: meeting) }
            .buttonStyle(.plain)
            .interactiveRow(background: background)
            .swipeActions(edge: .leading, allowsFullSwipe: true) { pinAction(meeting) }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                deleteAction(meeting)
                Menu {
                    if folders.isEmpty { Text("Create a folder in the Folders tab first.") }
                    ForEach(folders) { folder in
                        Button(folder.name) { move(meeting.id, folder.id) }
                    }
                } label: { Label("Move", systemImage: "folder") }
                .tint(MeetingPalette.inkSoft)
            }
            .contextMenu {
                MeetingPinButton(isPinned: meeting.isPinned) { togglePin(meeting.id) }
                Menu("Move to Folder", systemImage: "folder") {
                    if folders.isEmpty { Text("Create a folder in the Folders tab first.") }
                    ForEach(folders) { folder in Button(folder.name) { move(meeting.id, folder.id) } }
                }
                MeetingDeleteButton { delete(meeting.id) }
            }
    }

    private func pinAction(_ meeting: Meeting) -> some View {
        MeetingPinButton(isPinned: meeting.isPinned) { togglePin(meeting.id) }
        .tint(MeetingPalette.darkBrown)
    }

    private func deleteAction(_ meeting: Meeting) -> some View {
        MeetingDeleteButton { delete(meeting.id) }
    }
}

extension View {
    func interactiveRow(background: Color) -> some View {
        listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
            .listRowSeparator(.hidden)
            .listRowBackground(background)
    }
}

#Preview("Home Screen") {
    NavigationStack {
        InteractiveHomeScreen(
            meetings: MeetingMockData.recentMeetings,
            folders: MeetingMockData.folders,
            recentlyDeleted: [],
            openMeeting: { _ in },
            togglePin: { _ in },
            delete: { _ in },
            move: { _, _ in }
        )
    }
}
