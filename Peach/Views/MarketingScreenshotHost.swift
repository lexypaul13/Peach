#if DEBUG
import SwiftUI

/// Reproducible App Store captures with fictional, in-memory content.
/// Never opens the user's library, microphone, or installed models.
struct MarketingScreenshotHost: View {
    @State private var app: PeachAppViewModel
    @State private var chat: MeetingChatViewModel
    private let meeting: Meeting
    private let arguments = ProcessInfo.processInfo.arguments

    init() {
        let transcript = [
            TranscriptSegment(speaker: "MAYA", timestamp: "00:42", text: "Let's launch the new collection on October 12. That gives us time to get the photography right."),
            TranscriptSegment(speaker: "ALEX", timestamp: "02:18", text: "I'll share the updated lookbook by Friday. We should lead with the everyday pieces."),
            TranscriptSegment(speaker: "JON", timestamp: "08:04", text: "Agreed. Let's keep the first collection to six pieces and send the preview to our early customers."),
            TranscriptSegment(speaker: "MAYA", timestamp: "17:36", text: "We'll meet next Tuesday to review the photos and confirm the launch email.")
        ]
        let summary = "The team agreed to launch the autumn collection on October 12, with six carefully chosen pieces and an early preview for existing customers.\n\nCreative direction\nThe campaign will focus on everyday pieces, natural light, and a warm, understated palette. Product photography should show how the collection fits into real routines.\n\nNext steps\nAlex will share the updated lookbook by Friday. Maya will coordinate photography and prepare the customer preview. Jon will draft the launch email.\n\nLooking ahead\nThe team will meet next Tuesday to review the photos, check the final selection, and confirm the launch email."
        let main = Meeting(title: "Autumn launch planning", date: "TODAY · 10:30 AM", duration: "24 MIN", summary: summary, personalNotes: "", isPinned: true,
            attachments: [MeetingAttachment(name: "Autumn lookbook.pdf", kind: "PDF", symbol: "doc.richtext")], transcript: transcript, actionItems: [])
        meeting = main
        let others = [
            Meeting(title: "Weekly studio catch-up", date: "YESTERDAY · 9:00 AM", duration: "18 MIN", summary: "The studio reviewed this week's creative work and upcoming deadlines.", personalNotes: "", isPinned: false, attachments: [], transcript: [], actionItems: []),
            Meeting(title: "Customer research", date: "SEP 8 · 2:00 PM", duration: "32 MIN", summary: "Customers prefer versatile pieces they can wear throughout the week.", personalNotes: "", isPinned: false, attachments: [], transcript: [], actionItems: []),
            Meeting(title: "Coffee with Maya", date: "SEP 7 · 11:00 AM", duration: "21 MIN", summary: "Maya shared ideas for the next collection and the studio's creative direction.", personalNotes: "", isPinned: false, attachments: [], transcript: [], actionItems: [])
        ]
        let meetings = [main] + others
        let folders = ["Projects", "Studio", "Research", "1:1s"].map { MeetingFolder(name: $0, detail: "", accent: .brown) }
        let contents = Dictionary(uniqueKeysWithValues: zip(folders, meetings).map { ($0.id, Set([$1.id])) })
        let sources = MeetingChatIndex.sources(for: [main]).filter { $0.section == "Transcript" && $0.timestamp == "00:42" }
        let conversation = MeetingConversation(scope: .allMeetings, messages: [
            ChatMessage(isUser: true, text: "When are we launching the autumn collection?"),
            ChatMessage(isUser: false, text: "The autumn collection is planned for October 12. Maya proposed the date during your launch planning meeting so there's time to finish the photography. [s1]", sources: sources),
            ChatMessage(isUser: true, text: "What do I need to do first?"),
            ChatMessage(isUser: false, text: "Share the updated lookbook by Friday, with the everyday pieces up front. The team will review the photos together next Tuesday. [s1]", sources: MeetingChatIndex.sources(for: [main]).filter { $0.section == "Summary" })
        ])
        let repository = InMemoryMeetingLibraryRepository(snapshot: MeetingLibrarySnapshot(meetings: meetings, folders: folders, folderContents: contents, recentlyDeleted: [], conversations: [conversation]))
        let app = PeachAppViewModel(repository: repository, processor: TimedMockMeetingProcessor(), dateProvider: SystemDateProvider())
        if ProcessInfo.processInfo.arguments.contains("--marketing-recording") {
            app.openRecording()
            app.activeRecording?.title = "Studio check-in"
        }
        _app = State(initialValue: app)
        let chat = MeetingChatViewModel(repository: repository, service: PreviewMeetingChatService())
        chat.select(conversation)
        _chat = State(initialValue: chat)
    }

    var body: some View {
        Group {
            if arguments.contains("--marketing-chat") {
                MeetingChatView(model: chat, dismiss: {})
            } else if arguments.contains("--marketing-summary") {
                NavigationStack { MeetingFullSummaryView(meeting: meeting, save: { _ in nil }) }
            } else {
                PeachInteractiveAppFlow(viewModel: app)
            }
        }
    }
}
#endif
