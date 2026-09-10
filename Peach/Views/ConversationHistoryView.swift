import SwiftUI

struct ConversationHistoryView: View {
    @Bindable var model: MeetingChatViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var deletionError: String?

    var body: some View {
        NavigationStack {
            List {
                VStack(alignment: .leading, spacing: 8) {
                    Text("SAVED CONVERSATIONS").font(.meetingLabel()).tracking(1.5)
                    Text("Chat history").font(.meetingDisplay(45)).fontWeight(.medium).tracking(-1.5)
                }.interactiveRow(background: MeetingPalette.beige)
                RuleSectionHeader(index: "01", title: "Recent chats", detail: "\(model.history.count) SAVED")
                    .interactiveRow(background: MeetingPalette.beige)
                if let deletionError {
                    Text(deletionError).font(.callout).foregroundStyle(MeetingPalette.darkBrown)
                        .interactiveRow(background: MeetingPalette.beige)
                        .accessibilityIdentifier("chat-history-delete-error")
                }
                if model.history.isEmpty {
                    Text("No saved conversations yet. Start a chat with Peach and it will appear here.")
                        .font(.meetingDisplay(22, relativeTo: .title2))
                        .interactiveRow(background: MeetingPalette.beige)
                }
                ForEach(model.history) { chat in
                    Button { model.select(chat); dismiss() } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(chat.title).font(.meetingDisplay(22, relativeTo: .title2)).fontWeight(.medium).lineLimit(3)
                            Text(scopeLabel(chat.scope)).font(.meetingDisplay(14, relativeTo: .subheadline)).lineLimit(2)
                            Text(chat.updatedAt, format: .dateTime.month(.abbreviated).day().year().hour().minute())
                                .font(.meetingLabel(10)).tracking(1).opacity(0.72)
                        }
                        .padding(.vertical, 14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .interactiveRow(background: MeetingPalette.beige)
                    .accessibilityIdentifier("chat-history-" + chat.id.uuidString)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        MeetingDeleteButton {
                            deletionError = model.delete(chat.id) ? nil : model.error
                        }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(MeetingPalette.beige)
            .foregroundStyle(MeetingPalette.black)
            .navigationTitle("Chat history")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private func scopeLabel(_ scope: ChatScope) -> String {
        if case .meeting(let id) = scope {
            return model.meetings.first { $0.id == id }?.title ?? "Unavailable meeting"
        }
        return "All meetings"
    }
}
