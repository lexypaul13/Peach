import SwiftUI
import Observation

// MARK: - Editable Static Data

enum MeetingMockData {
    static var librarySnapshot: MeetingLibrarySnapshot {
        MeetingLibrarySnapshot(
            meetings: recentMeetings,
            folders: folders,
            folderContents: Dictionary(uniqueKeysWithValues: folders.enumerated().map { index, folder in
                (folder.id, index < recentMeetings.count ? Set([recentMeetings[index].id]) : Set<UUID>())
            }),
            recentlyDeleted: []
        )
    }

    static let attachments = [
        MeetingAttachment(name: "Q4-roadmap.pdf", kind: "PDF · 2.4 MB", symbol: "doc.richtext"),
        MeetingAttachment(name: "Research board", kind: "LINK", symbol: "link"),
        MeetingAttachment(name: "Prototype-06.png", kind: "IMAGE", symbol: "photo"),
        MeetingAttachment(name: "Metrics.csv", kind: "SHEET", symbol: "tablecells")
    ]

    static let transcript = [
        TranscriptSegment(
            speaker: "MAYA",
            timestamp: "00:42",
            text: "The strongest signal is that people want the capture flow to disappear into the meeting."
        ),
        TranscriptSegment(
            speaker: "ALEX",
            timestamp: "02:18",
            text: "Let’s keep the first release local-first, fast, and deliberately narrow."
        ),
        TranscriptSegment(
            speaker: "JON",
            timestamp: "08:04",
            text: "The prototype should make action items feel concrete without pretending every sentence is a task."
        ),
        TranscriptSegment(
            speaker: "MAYA",
            timestamp: "17:36",
            text: "We can test both a summary-led detail page and a transcript-led version before committing."
        )
    ]

    static let actionItems = [
        MeetingActionItem(title: "Share revised recording prototype", owner: "ALEX · TUE", isComplete: false),
        MeetingActionItem(title: "Recruit five local-first users", owner: "MAYA · FRI", isComplete: false),
        MeetingActionItem(title: "Archive the old onboarding deck", owner: "JON · DONE", isComplete: true),
        MeetingActionItem(title: "Document export edge cases", owner: "ALEX · NEXT WEEK", isComplete: false),
        MeetingActionItem(title: "Review accessibility at larger text sizes", owner: "MAYA · THU", isComplete: false)
    ]

    static let recentMeetings = [
        Meeting(
            title: "Product critique: making meeting memory feel calm",
            date: "TODAY · 10:30 AM",
            duration: "42 MIN",
            summary: "The team aligned on a quieter capture experience, a local-first foundation, and two detail-page directions to prototype.",
            personalNotes: "The beige direction felt warmer. Keep the record action unmistakable and avoid dashboard density.",
            isPinned: true,
            attachments: Array(attachments.prefix(3)),
            transcript: transcript,
            actionItems: Array(actionItems.prefix(3))
        ),
        Meeting(
            title: "Weekly studio stand-up",
            date: "AUG 30 · 9:00 AM",
            duration: "18 MIN",
            summary: "Short status round covering prototype progress and research scheduling.",
            personalNotes: "Follow up with Maya after research.",
            isPinned: false,
            attachments: [],
            transcript: Array(transcript.prefix(2)),
            actionItems: Array(actionItems.prefix(2))
        ),
        Meeting(
            title: "An unusually long meeting title about the launch narrative, the early customer cohort, and what we refuse to compromise",
            date: "AUG 28 · 2:15 PM",
            duration: "1 HR 27 MIN",
            summary: "A broad working session on launch language, product principles, and the first cohort.",
            personalNotes: "The phrase “memory without surveillance” landed well.",
            isPinned: true,
            attachments: attachments,
            transcript: transcript + transcript,
            actionItems: actionItems
        )
    ]

    static let folders = [
        MeetingFolder(name: "Product", detail: "UPDATED TODAY", accent: .brown),
        MeetingFolder(name: "Research", detail: "3 PINNED", accent: .beige),
        MeetingFolder(name: "1:1s", detail: "ALEX, MAYA, JON", accent: .black),
        MeetingFolder(name: "Studio", detail: "UPDATED FRIDAY", accent: .beige),
        MeetingFolder(name: "Archive", detail: "2025–2026", accent: .black),
        MeetingFolder(name: "Launch", detail: "6 ACTION ITEMS", accent: .brown)
    ]
}
