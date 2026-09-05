import SwiftUI
import Observation

// MARK: - Home Explorations

struct HomeEditorialVariation: View {
    let meetings: [Meeting]
    let folders: [MeetingFolder]

    init(
        meetings: [Meeting] = MeetingMockData.recentMeetings,
        folders: [MeetingFolder] = MeetingMockData.folders
    ) {
        self.meetings = meetings
        self.folders = folders
    }

    var body: some View {
        MeetingCanvas(background: MeetingPalette.beige) {
            VStack(alignment: .leading, spacing: 30) {
                EditorialHeader(eyebrow: "MONDAY · AUGUST 31", title: "Your meeting\nmemory.", trailingSymbol: "magnifyingglass")
                RecordAction()
                RuleSectionHeader(index: "01", title: "Pinned", detail: "\(meetings.filter(\.isPinned).count) NOTES")
                ForEach(Array(meetings.filter(\.isPinned).prefix(2).enumerated()), id: \.element.id) { index, meeting in
                    MeetingRow(meeting: meeting, numbered: String(format: "%02d", index + 1))
                    Rectangle().frame(height: 1)
                }
                RuleSectionHeader(index: "02", title: "Folders", detail: "SEE ALL")
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(folders.prefix(3)) { folder in
                            FolderCard(folder: folder, compact: true, meetingCount: MeetingMockData.librarySnapshot.folderMeetingCount(id: folder.id)).frame(width: 178)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
    }
}

struct HomeCompactVariation: View {
    let meetings: [Meeting]

    init(meetings: [Meeting] = MeetingMockData.recentMeetings) {
        self.meetings = meetings
    }

    var body: some View {
        MeetingCanvas {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("PEACH / NOTES")
                        .font(.meetingLabel())
                        .fontWeight(.bold)
                        .tracking(1.5)
                    Spacer()
                    Image(systemName: "magnifyingglass")
                }
                RecordAction(compact: true)
                HStack(alignment: .bottom) {
                    Text("Recent")
                        .font(.meetingDisplay(38))
                        .fontWeight(.medium)
                    Spacer()
                    Text("\(meetings.count) MEETINGS")
                        .font(.meetingLabel(9))
                }
                VStack(spacing: 0) {
                    ForEach(Array(meetings.enumerated()), id: \.element.id) { index, meeting in
                        MeetingRow(meeting: meeting, numbered: String(format: "%02d", index + 1))
                        if index < meetings.count - 1 { Rectangle().frame(height: 1) }
                    }
                }
                RuleSectionHeader(index: nil, title: "Quick folders")
                HStack(spacing: 8) {
                    ForEach(MeetingMockData.folders.prefix(3)) { folder in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(folder.name).font(.meetingDisplay(16, relativeTo: .body)).fontWeight(.medium)
                            Text("\(MeetingMockData.librarySnapshot.folderMeetingCount(id: folder.id))").font(.meetingLabel()).monospacedDigit()
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(MeetingPalette.beige, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
            }
        }
    }
}

struct HomeCardStackVariation: View {
    let meetings: [Meeting]

    init(meetings: [Meeting] = MeetingMockData.recentMeetings) {
        self.meetings = meetings
    }

    var body: some View {
        MeetingCanvas(background: MeetingPalette.black, foreground: MeetingPalette.white) {
            VStack(alignment: .leading, spacing: 24) {
                EditorialHeader(eyebrow: "LOCAL NOTES · 12:08", title: "Good\nafternoon.", trailingSymbol: "folder")
                RecordAction()
                RuleSectionHeader(index: nil, title: "On your desk", detail: "SWIPE")
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(Array(meetings.enumerated()), id: \.element.id) { index, meeting in
                            MeetingCard(
                                meeting: meeting,
                                fill: index == 1 ? MeetingPalette.brown : MeetingPalette.beige
                            )
                            .frame(width: 292)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                HStack {
                    Text("6 FOLDERS").font(.meetingLabel()).tracking(1)
                    Spacer()
                    Text("82 NOTES").font(.meetingLabel()).tracking(1)
                }
                .padding(.vertical, 18)
                .overlay(alignment: .top) { Rectangle().frame(height: 1) }
            }
        }
    }
}

// MARK: - Record Meeting Explorations

struct RecordMeetingImmersiveVariation: View {
    @State private var notes = "The beige direction feels calmer. Ask about export at the end."

    var body: some View {
        MeetingCanvas(background: MeetingPalette.black, foreground: MeetingPalette.white) {
            VStack(alignment: .leading, spacing: 30) {
                HStack {
                    Text("RECORDING").font(.meetingLabel()).fontWeight(.bold).tracking(2)
                    Circle().fill(MeetingPalette.brown).frame(width: 10, height: 10)
                    Spacer()
                    Text("LOCAL ONLY").font(.meetingLabel(9)).opacity(0.7)
                }
                Text("24:18")
                    .font(.meetingDisplay(76))
                    .fontWeight(.medium)
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                WaveformPlaceholder(color: MeetingPalette.brown)
                    .frame(height: 92)
                RecordingControls(inverted: true)
                    .frame(maxWidth: .infinity)
                RuleSectionHeader(index: "01", title: "Live notes")
                TextEditor(text: $notes)
                    .font(.meetingDisplay(18, relativeTo: .body))
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 170)
                    .padding(14)
                    .background(MeetingPalette.inkSoft, in: RoundedRectangle(cornerRadius: 24))
                    .foregroundStyle(MeetingPalette.white)
            }
        }
    }
}

struct RecordMeetingEditorialVariation: View {
    @State private var notes = "Decision: keep the first prototype deliberately narrow."

    var body: some View {
        MeetingCanvas(background: MeetingPalette.beige) {
            VStack(alignment: .leading, spacing: 28) {
                EditorialHeader(eyebrow: "ACTIVE SESSION · PRODUCT", title: "Weekly product\ncritique")
                HStack(alignment: .lastTextBaseline) {
                    Text("08")
                    Text(":")
                    Text("42")
                    Spacer()
                    Text("REC")
                        .font(.meetingLabel())
                        .fontWeight(.bold)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(MeetingPalette.brown, in: Capsule())
                }
                .font(.meetingDisplay(62))
                .monospacedDigit()
                WaveformPlaceholder().frame(height: 72)
                HStack {
                    RecordingControls(compact: true)
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text("3 MARKERS").font(.meetingLabel(9))
                        Text("NO CLOUD").font(.meetingLabel(9))
                    }
                }
                RuleSectionHeader(index: "01", title: "Write while listening")
                TextEditor(text: $notes)
                    .font(.meetingDisplay(20, relativeTo: .body))
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 220)
                    .padding(14)
                    .background(MeetingPalette.white, in: RoundedRectangle(cornerRadius: 28))
            }
        }
    }
}

struct RecordMeetingCompactVariation: View {
    @State private var notes = ""

    var body: some View {
        MeetingCanvas {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("RECORDING NOW").font(.meetingLabel()).tracking(1.5)
                        Text("Untitled meeting").font(.meetingDisplay(26, relativeTo: .title2)).fontWeight(.medium)
                    }
                    Spacer()
                    Circle().fill(MeetingPalette.brown).frame(width: 14, height: 14)
                }
                HStack(spacing: 18) {
                    Text("03:11")
                        .font(.meetingDisplay(50))
                        .monospacedDigit()
                    WaveformPlaceholder(color: MeetingPalette.brown, barCount: 16)
                        .frame(height: 48)
                }
                .padding(18)
                .background(MeetingPalette.black, in: RoundedRectangle(cornerRadius: 26))
                .foregroundStyle(MeetingPalette.white)
                HStack {
                    RecordingControls(compact: true)
                    Spacer()
                    Button("Add marker", systemImage: "bookmark") { }
                        .font(.meetingLabel())
                        .foregroundStyle(MeetingPalette.black)
                }
                RuleSectionHeader(index: nil, title: "Notes", detail: "OPTIONAL")
                ZStack(alignment: .topLeading) {
                    if notes.isEmpty {
                        Text("Type a thought without interrupting the room…")
                            .font(.meetingDisplay(17, relativeTo: .body))
                            .foregroundStyle(.secondary)
                            .padding(18)
                    }
                    TextEditor(text: $notes)
                        .scrollContentBackground(.hidden)
                        .font(.meetingDisplay(17, relativeTo: .body))
                        .padding(10)
                        .frame(minHeight: 280)
                }
                .background(MeetingPalette.beige, in: RoundedRectangle(cornerRadius: 24))
            }
        }
    }
}

// MARK: - Meeting Detail Explorations

struct MeetingDetailSummaryFirstVariation: View {
    let meeting: Meeting

    init(meeting: Meeting = MeetingMockData.recentMeetings[0]) {
        self.meeting = meeting
    }

    var body: some View {
        MeetingCanvas(background: MeetingPalette.beige) {
            VStack(alignment: .leading, spacing: 28) {
                EditorialHeader(eyebrow: "\(meeting.date) · \(meeting.duration)", title: meeting.title, trailingSymbol: "ellipsis")
                AudioPlayerPlaceholder()
                RuleSectionHeader(index: "01", title: "Summary")
                Text(meeting.summary)
                    .font(.meetingDisplay(25, relativeTo: .title2))
                    .lineSpacing(6)
                RuleSectionHeader(index: "02", title: "Action items", detail: "\(meeting.actionItems.count)")
                ForEach(meeting.actionItems) { item in
                    ActionItemRow(item: item)
                    Rectangle().frame(height: 1).opacity(0.2)
                }
                RuleSectionHeader(index: "03", title: "Attachments")
                ScrollView(.horizontal) {
                    HStack { ForEach(meeting.attachments) { AttachmentThumbnail(attachment: $0) } }
                }
                .scrollIndicators(.hidden)
                RuleSectionHeader(index: "04", title: "Personal notes")
                Text(meeting.personalNotes).font(.meetingDisplay(18, relativeTo: .body)).lineSpacing(5)
                RuleSectionHeader(index: "05", title: "Transcript", detail: "PREVIEW")
                ForEach(meeting.transcript.prefix(2)) { TranscriptRow(segment: $0) }
            }
        }
    }
}

struct MeetingDetailTranscriptFirstVariation: View {
    let meeting: Meeting

    init(meeting: Meeting = MeetingMockData.recentMeetings[2]) {
        self.meeting = meeting
    }

    var body: some View {
        MeetingCanvas(background: MeetingPalette.black, foreground: MeetingPalette.white) {
            VStack(alignment: .leading, spacing: 24) {
                Text("TRANSCRIPT / 01")
                    .font(.meetingLabel())
                    .tracking(1.6)
                    .foregroundStyle(MeetingPalette.brown)
                Text(meeting.title)
                    .font(.meetingDisplay(39))
                    .fontWeight(.medium)
                    .tracking(-1)
                HStack {
                    Text(meeting.date)
                    Spacer()
                    Text(meeting.duration)
                }
                .font(.meetingLabel(10))
                .tracking(1)
                AudioPlayerPlaceholder(dark: true)
                ForEach(meeting.transcript.prefix(6)) { segment in
                    TranscriptRow(segment: segment, inverted: true)
                    Rectangle().frame(height: 1).opacity(0.3)
                }
                RuleSectionHeader(index: "02", title: "Working summary")
                Text(meeting.summary)
                    .font(.meetingDisplay(22, relativeTo: .title2))
                    .foregroundStyle(MeetingPalette.beige)
                RuleSectionHeader(index: "03", title: "Open actions", detail: "\(meeting.actionItems.count)")
                ForEach(meeting.actionItems) { ActionItemRow(item: $0, accent: MeetingPalette.brown) }
                RuleSectionHeader(index: "04", title: "Attachments", detail: "\(meeting.attachments.count)")
                ScrollView(.horizontal) {
                    HStack { ForEach(meeting.attachments) { AttachmentThumbnail(attachment: $0, dark: true) } }
                }
                .scrollIndicators(.hidden)
                RuleSectionHeader(index: "05", title: "Personal note")
                Text(meeting.personalNotes).font(.meetingDisplay(18, relativeTo: .body))
            }
        }
    }
}

struct MeetingDetailNotebookVariation: View {
    let meeting: Meeting

    init(meeting: Meeting = MeetingMockData.recentMeetings[1]) {
        self.meeting = meeting
    }

    var body: some View {
        MeetingCanvas {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Text("MEETING NOTE").font(.meetingLabel()).fontWeight(.bold).tracking(1.5)
                    Spacer()
                    Text(meeting.duration).font(.meetingLabel())
                }
                Text(meeting.title)
                    .font(.meetingDisplay(44))
                    .fontWeight(.medium)
                Text(meeting.date).font(.meetingLabel()).tracking(1)
                AudioPlayerPlaceholder()
                Text("The short version")
                    .font(.meetingLabel()).fontWeight(.bold).tracking(1)
                Text(meeting.summary)
                    .font(.meetingDisplay(23, relativeTo: .title2))
                    .padding(.vertical, 20)
                    .overlay(alignment: .top) { Rectangle().frame(height: 1) }
                    .overlay(alignment: .bottom) { Rectangle().frame(height: 1) }
                RuleSectionHeader(index: nil, title: "Actions")
                ForEach(meeting.actionItems) { ActionItemRow(item: $0) }
                RuleSectionHeader(index: nil, title: "Attachments", detail: meeting.attachments.isEmpty ? "NONE" : "\(meeting.attachments.count)")
                if meeting.attachments.isEmpty {
                    Text("No files were attached to this meeting.")
                        .font(.meetingDisplay(17, relativeTo: .body))
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 24)
                }
                RuleSectionHeader(index: nil, title: "Margin notes")
                Text(meeting.personalNotes)
                    .font(.meetingDisplay(18, relativeTo: .body))
                    .padding(18)
                    .background(MeetingPalette.brown, in: RoundedRectangle(cornerRadius: 22))
                RuleSectionHeader(index: nil, title: "Transcript preview")
                ForEach(meeting.transcript.prefix(2)) { TranscriptRow(segment: $0) }
            }
        }
    }
}

// MARK: - Folder Explorations

struct FoldersGridVariation: View {
    let folders: [MeetingFolder]

    init(folders: [MeetingFolder] = MeetingMockData.folders) {
        self.folders = folders
    }

    var body: some View {
        MeetingCanvas(background: MeetingPalette.beige) {
            VStack(alignment: .leading, spacing: 24) {
                EditorialHeader(eyebrow: "LIBRARY · \(folders.count) FOLDERS", title: "Everything,\nin its place.", trailingSymbol: "plus")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(folders) { FolderCard(folder: $0, compact: true, meetingCount: MeetingMockData.librarySnapshot.folderMeetingCount(id: $0.id)) }
                }
            }
        }
    }
}

struct FoldersIndexVariation: View {
    let folders: [MeetingFolder]

    init(folders: [MeetingFolder] = MeetingMockData.folders) {
        self.folders = folders
    }

    var body: some View {
        MeetingCanvas {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .bottom) {
                    Text("Folders").font(.meetingDisplay(50)).fontWeight(.medium)
                    Spacer()
                    Text("A–Z").font(.meetingLabel()).tracking(1)
                }
                ForEach(Array(folders.enumerated()), id: \.element.id) { index, folder in
                    Rectangle().frame(height: 1)
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text(String(format: "%02d", index + 1))
                            .font(.meetingLabel(10)).monospacedDigit()
                        Text(folder.name)
                            .font(.meetingDisplay(29, relativeTo: .title))
                            .fontWeight(.medium)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("\(MeetingMockData.librarySnapshot.folderMeetingCount(id: folder.id))").font(.meetingDisplay(20, relativeTo: .title3)).monospacedDigit()
                            Text("NOTES").font(.meetingLabel(8))
                        }
                    }
                    .padding(.vertical, 9)
                }
                Rectangle().frame(height: 1)
                RecordAction(compact: true)
            }
        }
    }
}

struct FoldersEmptyVariation: View {
    var body: some View {
        MeetingCanvas(background: MeetingPalette.black, foreground: MeetingPalette.white) {
            VStack(alignment: .leading, spacing: 26) {
                EditorialHeader(eyebrow: "LIBRARY / EMPTY", title: "A little room\nto begin.", trailingSymbol: "plus")
                Spacer(minLength: 70)
                RoundedRectangle(cornerRadius: 34)
                    .stroke(MeetingPalette.beige.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [7, 7]))
                    .frame(height: 300)
                    .overlay {
                        VStack(spacing: 16) {
                            Image(systemName: "folder.badge.plus")
                                .font(.system(size: 38))
                                .foregroundStyle(MeetingPalette.brown)
                                .accessibilityHidden(true)
                            Text("No folders yet")
                                .font(.meetingDisplay(27, relativeTo: .title2))
                            Text("Create one when a group of meetings\nstarts to belong together.")
                                .font(.meetingDisplay(16, relativeTo: .body))
                                .multilineTextAlignment(.center)
                                .foregroundStyle(MeetingPalette.beige)
                        }
                    }
                Button("Create first folder", systemImage: "plus") { }
                    .font(.meetingDisplay(18, relativeTo: .body))
                    .fontWeight(.medium)
                    .padding(18)
                    .frame(maxWidth: .infinity)
                    .background(MeetingPalette.brown, in: RoundedRectangle(cornerRadius: 22))
                    .foregroundStyle(MeetingPalette.black)
            }
        }
    }
}

// MARK: - Search Explorations

struct SearchEditorialVariation: View {
    let meetings: [Meeting]

    init(meetings: [Meeting] = MeetingMockData.recentMeetings) {
        self.meetings = meetings
    }

    var body: some View {
        MeetingCanvas(background: MeetingPalette.beige) {
            VStack(alignment: .leading, spacing: 24) {
                EditorialHeader(eyebrow: "SEARCH / ALL NOTES", title: "Find the\nexact thought.")
                SearchFieldMock(query: "local first")
                RuleSectionHeader(index: nil, title: "3 results", detail: "EVERYWHERE")
                ForEach(Array(meetings.enumerated()), id: \.element.id) { index, meeting in
                    VStack(alignment: .leading, spacing: 10) {
                        MeetingRow(meeting: meeting, numbered: String(format: "%02d", index + 1))
                        Text(index == 0 ? "“…a quieter capture experience and a local-first foundation…”" : "“The first release stays local-first, fast, and narrow.”")
                            .font(.meetingDisplay(15, relativeTo: .body))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 38)
                    }
                    Rectangle().frame(height: 1)
                }
                RuleSectionHeader(index: nil, title: "Folder match")
                FolderCard(folder: MeetingMockData.folders[0], compact: true, meetingCount: MeetingMockData.librarySnapshot.folderMeetingCount(id: MeetingMockData.folders[0].id))
            }
        }
    }
}

struct SearchFacetedVariation: View {
    var body: some View {
        MeetingCanvas {
            VStack(alignment: .leading, spacing: 20) {
                Text("Search").font(.meetingDisplay(50)).fontWeight(.medium)
                SearchFieldMock(query: "prototype")
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(["ALL 12", "TITLES 3", "TRANSCRIPT 7", "NOTES 1", "FOLDERS 1"], id: \.self) { label in
                            Text(label)
                                .font(.meetingLabel(9))
                                .tracking(0.8)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 9)
                                .background(label.hasPrefix("ALL") ? MeetingPalette.black : MeetingPalette.beige, in: Capsule())
                                .foregroundStyle(label.hasPrefix("ALL") ? MeetingPalette.white : MeetingPalette.black)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                RuleSectionHeader(index: "01", title: "Titles", detail: "3")
                ForEach(MeetingMockData.recentMeetings.prefix(2)) { MeetingRow(meeting: $0) }
                RuleSectionHeader(index: "02", title: "Transcript", detail: "7")
                ForEach(MeetingMockData.transcript.prefix(3)) { segment in
                    TranscriptRow(segment: segment)
                    Rectangle().frame(height: 1).opacity(0.2)
                }
                RuleSectionHeader(index: "03", title: "Personal notes", detail: "1")
                Text("The recording prototype should feel almost invisible once the meeting begins.")
                    .font(.meetingDisplay(20, relativeTo: .title3))
                    .padding(18)
                    .background(MeetingPalette.brown, in: RoundedRectangle(cornerRadius: 22))
            }
        }
    }
}

struct SearchEmptyVariation: View {
    var body: some View {
        MeetingCanvas(background: MeetingPalette.black, foreground: MeetingPalette.white) {
            VStack(alignment: .leading, spacing: 24) {
                EditorialHeader(eyebrow: "SEARCH / 0 RESULTS", title: "Nothing here\nfor “budget”.")
                SearchFieldMock(query: "budget", dark: true)
                Rectangle().fill(MeetingPalette.white).frame(height: 1)
                VStack(alignment: .leading, spacing: 18) {
                    Text("TRY ANOTHER ANGLE")
                        .font(.meetingLabel())
                        .tracking(1.5)
                        .foregroundStyle(MeetingPalette.brown)
                    Text("Search a person, phrase, folder, or something you remember hearing.")
                        .font(.meetingDisplay(28, relativeTo: .title2))
                        .foregroundStyle(MeetingPalette.beige)
                    HStack {
                        Text("“launch”")
                        Text("“Maya”")
                        Text("“prototype”")
                    }
                    .font(.meetingLabel())
                    .padding(.top, 8)
                }
                .padding(.vertical, 34)
                Spacer(minLength: 120)
                Text("YOUR NOTES STAY ON THIS DEVICE")
                    .font(.meetingLabel(9))
                    .tracking(1.3)
                    .opacity(0.55)
            }
        }
    }
}

// MARK: - Previews

#Preview("Home — Editorial") {
    HomeEditorialVariation(
        meetings: MeetingMockData.recentMeetings,
        folders: MeetingMockData.folders
    )
}

#Preview("Home — Compact") {
    HomeCompactVariation(meetings: MeetingMockData.recentMeetings)
}

#Preview("Home — Card Stack") {
    HomeCardStackVariation(meetings: MeetingMockData.recentMeetings)
}

#Preview("Record Meeting — Immersive") {
    NavigationStack {
        RecordMeetingImmersiveVariation()
    }
}

#Preview("Record Meeting — Editorial") {
    NavigationStack {
        RecordMeetingEditorialVariation()
    }
}

#Preview("Record Meeting — Compact") {
    NavigationStack {
        RecordMeetingCompactVariation()
    }
}

#Preview("Meeting Detail — Summary First") {
    NavigationStack {
        MeetingDetailSummaryFirstVariation(
            meeting: MeetingMockData.recentMeetings[0]
        )
    }
}

#Preview("Meeting Detail — Transcript First") {
    NavigationStack {
        MeetingDetailTranscriptFirstVariation(
            meeting: MeetingMockData.recentMeetings[2]
        )
    }
}

#Preview("Meeting Detail — Notebook") {
    NavigationStack {
        MeetingDetailNotebookVariation(
            meeting: MeetingMockData.recentMeetings[1]
        )
    }
}

#Preview("Folders — Grid") {
    FoldersGridVariation(folders: MeetingMockData.folders)
}

#Preview("Folders — Index") {
    FoldersIndexVariation(folders: MeetingMockData.folders)
}

#Preview("Folders — Empty") {
    FoldersEmptyVariation()
}

#Preview("Search — Editorial") {
    SearchEditorialVariation(meetings: MeetingMockData.recentMeetings)
}

#Preview("Search — Faceted") {
    SearchFacetedVariation()
}

#Preview("Search — Empty") {
    SearchEmptyVariation()
}
