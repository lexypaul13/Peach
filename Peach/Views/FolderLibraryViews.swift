import SwiftUI

struct InteractiveFolderDetailScreen: View {
    let folder: MeetingFolder
    let meetings: [Meeting]
    let open: (UUID) -> Void
    let remove: (UUID) -> Void
    let togglePin: (UUID) -> Void
    let delete: (UUID) -> Void
    var returnToFolders: (() -> Void)? = nil

    var body: some View {
        List {
            if let returnToFolders {
                Button(action: returnToFolders) {
                    Label("Folders", systemImage: "chevron.left")
                        .font(.meetingDisplay(17, relativeTo: .body))
                        .frame(minHeight: 44)
                }
                .foregroundStyle(MeetingPalette.black)
                .interactiveRow(background: MeetingPalette.beige)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(folder.detail).font(.meetingLabel()).tracking(1.4)
                Text(folder.name).font(.meetingDisplay(48)).fontWeight(.medium)
                Text("\(meetings.count) saved meeting transcripts")
                    .font(.meetingDisplay(17, relativeTo: .body)).foregroundStyle(.secondary)
            }
            .interactiveRow(background: MeetingPalette.beige)

            RuleSectionHeader(index: nil, title: "Meetings")
                .interactiveRow(background: MeetingPalette.beige)

            if meetings.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("This folder is empty.").font(.meetingDisplay(27, relativeTo: .title2))
                    Text("No meetings have been saved in this folder yet.")
                        .font(.meetingDisplay(17, relativeTo: .body)).foregroundStyle(.secondary)
                }
                .interactiveRow(background: MeetingPalette.beige)
            } else {
                ForEach(meetings) { meeting in
                    Button { open(meeting.id) } label: { MeetingRow(meeting: meeting) }
                        .buttonStyle(.plain)
                        .interactiveRow(background: MeetingPalette.beige)
                        .swipeActions(edge: .leading) {
                            MeetingPinButton(isPinned: meeting.isPinned) { togglePin(meeting.id) }
                            .tint(MeetingPalette.darkBrown)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            MeetingDeleteButton { delete(meeting.id) }
                            Button { remove(meeting.id) } label: { Label("Remove", systemImage: "folder.badge.minus") }
                                .tint(MeetingPalette.inkSoft)
                        }
                        .contextMenu {
                            Button("Remove from Folder", systemImage: "folder.badge.minus") { remove(meeting.id) }
                        }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(MeetingPalette.beige)
        .navigationTitle(folder.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("Folder Detail Screen") {
    NavigationStack {
        InteractiveFolderDetailScreen(
            folder: MeetingMockData.folders[0],
            meetings: Array(MeetingMockData.recentMeetings.prefix(2)),
            open: { _ in },
            remove: { _ in },
            togglePin: { _ in },
            delete: { _ in }
        )
    }
}
