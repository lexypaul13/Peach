import SwiftUI
import Observation

struct InteractiveStandaloneSearchScreen: View {
    @State private var viewModel: SearchViewModel
    let meetings: [Meeting]
    let showsBackButton: Bool
    let dismiss: () -> Void
    let open: (UUID) -> Void
    let delete: (UUID) -> Void

    init(
        meetings: [Meeting],
        showsBackButton: Bool = true,
        dismiss: @escaping () -> Void,
        open: @escaping (UUID) -> Void,
        delete: @escaping (UUID) -> Void
    ) {
        _viewModel = State(initialValue: SearchViewModel(meetings: meetings))
        self.showsBackButton = showsBackButton
        self.meetings = meetings
        self.dismiss = dismiss
        self.open = open
        self.delete = delete
    }

    var body: some View {
        @Bindable var viewModel = viewModel

        List {
            HStack {
                if showsBackButton {
                    GlassIconButton(title: "Back", systemImage: "chevron.backward", action: dismiss)
                }
                Text("Search")
                    .font(.meetingDisplay(50))
                    .fontWeight(.medium)
                Spacer()
            }
            .interactiveRow(background: MeetingPalette.beige)

            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .accessibilityHidden(true)
                TextField(
                    "Search saved transcripts",
                    text: $viewModel.query,
                    prompt: Text("Search saved transcripts")
                        .foregroundStyle(MeetingPalette.black.opacity(0.6))
                )
                    .font(.meetingDisplay(17, relativeTo: .body))
                if !viewModel.query.isEmpty {
                    GlassIconButton(title: "Clear", systemImage: "xmark", size: 44, action: viewModel.clear)
                }
            }
            .padding(.horizontal, 18)
            .frame(minHeight: 56)
            .background(MeetingPalette.white, in: RoundedRectangle(cornerRadius: 20))
            .interactiveRow(background: MeetingPalette.beige)

            if viewModel.results.isEmpty {
                VStack(alignment: .leading, spacing: 18) {
                    RuleSectionHeader(index: nil, title: "No results")
                    Text("Nothing matched “\(viewModel.query)”. Try a person, title, note, or phrase from a transcript.")
                        .font(.meetingDisplay(25, relativeTo: .title2))
                }
                .interactiveRow(background: MeetingPalette.beige)
            } else {
                RuleSectionHeader(
                    index: "01",
                    title: viewModel.query.isEmpty ? "All saved meetings" : "Results",
                    detail: "\(viewModel.results.count)"
                )
                .interactiveRow(background: MeetingPalette.beige)

                ForEach(viewModel.results) { meeting in
                    Button { open(meeting.id) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            MeetingRow(meeting: meeting)
                            if let segment = meeting.transcript.first {
                                Text("“\(segment.text)”")
                                    .font(.meetingDisplay(14, relativeTo: .body))
                                    .foregroundStyle(MeetingPalette.black.opacity(0.65))
                                    .lineLimit(2)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .interactiveRow(background: MeetingPalette.beige)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        MeetingDeleteButton { delete(meeting.id) }
                    }
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(MeetingPalette.beige)
        .foregroundStyle(MeetingPalette.black)
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: meetings) { _, meetings in
            viewModel.updateMeetings(meetings)
        }
    }
}

struct InteractiveMissingMeetingScreen: View {
    var body: some View {
        MeetingCanvas(background: MeetingPalette.beige) {
            VStack(alignment: .leading, spacing: 16) {
                EditorialHeader(eyebrow: "RECENTLY DELETED", title: "This meeting\nwas moved.")
                Text("Return Home to see it in the mock Recently Deleted section.")
                    .font(.meetingDisplay(18, relativeTo: .body))
            }
        }
    }
}

#Preview("Standalone Search Screen") {
    NavigationStack {
        InteractiveStandaloneSearchScreen(
            meetings: MeetingMockData.recentMeetings,
            dismiss: { },
            open: { _ in },
            delete: { _ in }
        )
    }
}

#Preview("Missing Meeting Screen") {
    NavigationStack {
        InteractiveMissingMeetingScreen()
    }
}
