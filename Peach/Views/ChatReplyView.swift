import SwiftUI

/// One reply owns its text, activity and recovery controls. There is no second
/// error banner or empty assistant bubble competing with the answer.
struct ChatReplyView: View {
    let message: ChatMessage
    let streamingText: String
    let isResponding: Bool
    let stage: String?
    let allowsRetry: Bool
    let retryEnabled: Bool
    let retry: () -> Void
    let openSource: (ChatSource) -> Void
    let sourceState: (ChatSource) -> String?
    let sourceAvailable: (ChatSource) -> Bool

    @State private var showPartial = false
    @State private var showDetails = false
    @State private var showSources = false

    private var recoveredAnswer: String? { ChatResponsePolicy.recoveredNoEvidenceAnswer(message) }
    private var isUnfinished: Bool { message.status != .complete && recoveredAnswer == nil && !isResponding }
    private var text: String { isResponding ? streamingText : (recoveredAnswer ?? message.text) }
    private var citations: [ChatCitedSource] {
        ChatCitationValidator.citedSources(in: message.text, sources: message.sources)
    }
    private var activityLabel: String {
        switch stage {
        case "Finding relevant notes": "Looking through your meetings…"
        case "Writing answer" where !text.isEmpty: "Writing…"
        case "Checking source references", "Checking answer": "Checking the answer…"
        default: "Thinking…"
        }
    }
    private var coverageNote: String? {
        ChatResponsePolicy.coverageNote(for: message.notice)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if isUnfinished {
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Label(message.status == .failed ? "Couldn’t finish this answer." : "Response stopped.",
                          systemImage: message.status == .failed ? "exclamationmark.circle" : "pause.circle")
                        .font(.subheadline)
                        .foregroundStyle(MeetingPalette.darkBrown)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("chat-reply-status")
                    Spacer(minLength: 0)
                    if allowsRetry {
                        Button("Retry", systemImage: "arrow.clockwise", action: retry)
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                            .disabled(!retryEnabled)
                            .accessibilityIdentifier("chat-retry-answer")
                    }
                }
                if !message.text.isEmpty {
                    DisclosureGroup("Show partial answer", isExpanded: $showPartial) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Unverified draft").font(.caption).foregroundStyle(.secondary)
                            answerText(message.text)
                        }.padding(.top, 8)
                    }
                    .font(.subheadline)
                    .accessibilityIdentifier("chat-partial-answer")
                }
                details
            } else {
                if !text.isEmpty { answerText(text) }
                if !isResponding, recoveredAnswer != nil, allowsRetry {
                    Button("Search again", systemImage: "magnifyingglass", action: retry)
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: 44)
                        .disabled(!retryEnabled)
                        .accessibilityIdentifier("chat-search-again")
                }
                if isResponding {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small).tint(MeetingPalette.darkBrown)
                        Text(activityLabel).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 28)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("chat-reply-progress")
                } else if recoveredAnswer == nil {
                    if let coverageNote { Text(coverageNote).font(.caption).foregroundStyle(.secondary) }
                    if !citations.isEmpty {
                        DisclosureGroup(citations.count == 1 ? "1 source" : "\(citations.count) sources", isExpanded: $showSources) {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(citations) { citation in
                                    Button { openSource(citation.source) } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Label("[s\(citation.number)] \(citation.source.label)", systemImage: "text.quote")
                                                .multilineTextAlignment(.leading)
                                            if let state = sourceState(citation.source) { Text(state).foregroundStyle(.secondary) }
                                        }
                                        .font(.caption)
                                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    }
                                    .disabled(!sourceAvailable(citation.source))
                                }
                            }.padding(.top, 6)
                        }
                        .font(.subheadline)
                        .accessibilityIdentifier("chat-sources")
                    }
                    if coverageNote != nil && message.notice != "Preview answer" { details }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: message.status) {
            showPartial = false
            showDetails = false
        }
    }

    private func answerText(_ text: String) -> some View {
        Text(text)
            .font(.meetingDisplay(17, relativeTo: .body))
            .lineSpacing(5)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .accessibilityIdentifier("chat-answer-text")
    }

    @ViewBuilder private var details: some View {
        if let notice = message.notice, !notice.isEmpty {
            DisclosureGroup("Details", isExpanded: $showDetails) {
                Text(notice).font(.caption).foregroundStyle(.secondary)
                    .textSelection(.enabled).padding(.top, 6)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("chat-reply-details")
        }
    }
}
