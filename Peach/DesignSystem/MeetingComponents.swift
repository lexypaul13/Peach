import SwiftUI
import Observation

// MARK: - Reusable Components

struct OutlinedIconButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(title, systemImage: systemImage, action: action)
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .font(.title3)
            .frame(width: 44, height: 44)
            .overlay(Circle().stroke(MeetingPalette.black))
            .foregroundStyle(MeetingPalette.black)
    }
}

struct GlassIconButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    var size: CGFloat = 40
    let action: () -> Void

    var body: some View {
        if #available(iOS 26, *) {
            button
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
        } else {
            button
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
        }
    }

    private var button: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title3.weight(.semibold))
                .frame(width: size, height: size)
        }
        .foregroundStyle(Color.primary)
        .accessibilityLabel(title)
    }
}

struct GlassLabeledIconButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                icon
                Text(title)
                    .font(.meetingDisplay(17, relativeTo: .body))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(MeetingPalette.black)
    }

    @ViewBuilder
    private var icon: some View {
        if #available(iOS 26, *) {
            Image(systemName: systemImage)
                .font(.title3)
                .frame(width: 48, height: 48)
                .glassEffect(.regular.interactive(), in: .circle)
        } else {
            Image(systemName: systemImage)
                .font(.title3)
                .frame(width: 48, height: 48)
                .background(.ultraThinMaterial, in: Circle())
        }
    }
}

struct MeetingPinButton: View {
    let isPinned: Bool
    let action: () -> Void

    var body: some View {
        Button(
            isPinned ? "Unpin" : "Pin",
            systemImage: isPinned ? "pin.slash" : "pin",
            action: action
        )
    }
}

struct MeetingDeleteButton: View {
    let action: () -> Void

    var body: some View {
        Button("Delete", systemImage: "trash", role: .destructive, action: action)
    }
}

struct MeetingCanvas<Content: View>: View {
    var background: Color = MeetingPalette.white
    var foreground: Color = MeetingPalette.black
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            content
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.vertical, 18)
        }
        .background(background.ignoresSafeArea())
        .foregroundStyle(foreground)
    }
}

struct EditorialHeader: View {
    let eyebrow: String
    let title: String
    var trailingSymbol: String?

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(eyebrow)
                    .font(.meetingLabel())
                    .tracking(1.6)
                Text(title)
                    .font(.meetingDisplay(48))
                    .fontWeight(.medium)
                    .tracking(-1.8)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if let trailingSymbol {
                Image(systemName: trailingSymbol)
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .overlay(Circle().stroke(.primary, lineWidth: 1))
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Stands in for a navigation bar: a leading dismiss and an optional trailing cluster.
struct ScreenIconBar<Trailing: View>: View {
    let leadingSymbol: String
    let leadingLabel: LocalizedStringKey
    let leadingAction: () -> Void
    let trailing: Trailing

    init(leadingSymbol: String = "chevron.left",
         leadingLabel: LocalizedStringKey = "Back",
         leadingAction: @escaping () -> Void,
         @ViewBuilder trailing: () -> Trailing) {
        self.leadingSymbol = leadingSymbol
        self.leadingLabel = leadingLabel
        self.leadingAction = leadingAction
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 10) {
            GlassIconButton(title: leadingLabel, systemImage: leadingSymbol, action: leadingAction)
            Spacer(minLength: 8)
            trailing
        }
    }
}

extension ScreenIconBar where Trailing == EmptyView {
    init(leadingSymbol: String = "chevron.left",
         leadingLabel: LocalizedStringKey = "Back",
         leadingAction: @escaping () -> Void) {
        self.init(leadingSymbol: leadingSymbol, leadingLabel: leadingLabel,
                  leadingAction: leadingAction) { EmptyView() }
    }
}

/// Quiet supporting copy under a section rule. Never a row: it explains, it does not act.
struct SectionNote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.meetingLabel(13, relativeTo: .footnote))
            .foregroundStyle(.secondary)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct RuleSectionHeader: View {
    let index: String?
    let title: String
    var detail: String?

    var body: some View {
        VStack(spacing: 8) {
            Rectangle().frame(height: 1)
            HStack(alignment: .firstTextBaseline) {
                if let index {
                    Text(index).font(.meetingLabel()).monospacedDigit()
                }
                Text(title.uppercased())
                    .font(.meetingLabel())
                    .fontWeight(.bold)
                    .tracking(1.4)
                Spacer()
                if let detail {
                    Text(detail)
                        .font(.meetingLabel(10))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct MeetingRow: View {
    let meeting: Meeting
    var dark = false
    var numbered: String?

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            if let numbered {
                Text(numbered)
                    .font(.meetingLabel())
                    .monospacedDigit()
                    .frame(width: 24, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(meeting.title)
                    .font(.meetingDisplay(22, relativeTo: .title2))
                    .fontWeight(.medium)
                    .lineLimit(3)
                HStack {
                    Text(meeting.date)
                    Spacer()
                    Text(meeting.duration)
                }
                .font(.meetingLabel(10))
                .tracking(1)
                .opacity(0.72)
            }
            if meeting.isPinned {
                Image(systemName: "pin.fill")
                    .font(.caption)
                    .accessibilityLabel("Pinned")
            }
        }
        .padding(.vertical, 14)
        .foregroundStyle(dark ? MeetingPalette.white : MeetingPalette.black)
    }
}

struct MeetingCard: View {
    let meeting: Meeting
    var fill = MeetingPalette.beige
    var foreground = MeetingPalette.black

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                Text(meeting.date)
                Spacer()
                Text(meeting.duration)
            }
            .font(.meetingLabel(10))
            .tracking(1)
            Text(meeting.title)
                .font(.meetingDisplay(28, relativeTo: .title))
                .fontWeight(.medium)
                .lineLimit(4)
            HStack {
                Text("\(meeting.actionItems.count) ACTIONS")
                Spacer()
                Image(systemName: "arrow.up.right")
                    .accessibilityHidden(true)
            }
            .font(.meetingLabel(10))
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 220, alignment: .leading)
        .background(fill, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .foregroundStyle(foreground)
    }
}

struct FolderCard: View {
    let folder: MeetingFolder
    var compact = false
    var meetingCount = 0

    private var foreground: Color {
        folder.accent == .black ? MeetingPalette.white : MeetingPalette.black
    }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 14 : 30) {
            HStack {
                Image(systemName: "folder")
                Spacer()
                Text("\(meetingCount)")
                    .font(.meetingDisplay(compact ? 24 : 34, relativeTo: .title))
                    .monospacedDigit()
            }
            Spacer(minLength: 0)
            Text(folder.name)
                .font(.meetingDisplay(compact ? 21 : 27, relativeTo: .title2))
                .fontWeight(.medium)
                .lineLimit(2)
            Text(folder.detail)
                .font(.meetingLabel(9))
                .tracking(1)
                .opacity(0.75)
        }
        .padding(compact ? 16 : 20)
        .frame(maxWidth: .infinity, minHeight: compact ? 150 : 210, alignment: .leading)
        .background(folder.accent.color, in: RoundedRectangle(cornerRadius: compact ? 22 : 30, style: .continuous))
        .foregroundStyle(foreground)
    }
}

struct ActionItemRow: View {
    let item: MeetingActionItem
    var accent = MeetingPalette.brown

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: item.isComplete ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(item.isComplete ? accent : .primary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(item.title)
                    .font(.meetingDisplay(17, relativeTo: .body))
                    .strikethrough(item.isComplete)
                Text(item.owner)
                    .font(.meetingLabel(9))
                    .tracking(1)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .accessibilityElement(children: .combine)
    }
}

struct TranscriptRow: View {
    let segment: TranscriptSegment
    var inverted = false
    var textLineLimit: Int? = nil

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 4) {
            GridRow {
                Text(segment.timestamp)
                    .font(.meetingLabel(10))
                    .monospacedDigit()
                Text(segment.speaker)
                    .font(.meetingLabel(10))
                    .fontWeight(.bold)
                    .tracking(1)
            }
            GridRow {
                Color.clear.frame(width: 36, height: 1)
                Text(segment.text)
                    .lineLimit(textLineLimit)
                    .font(.meetingDisplay(17, relativeTo: .body))
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 12)
        .foregroundStyle(inverted ? MeetingPalette.white : MeetingPalette.black)
        .accessibilityElement(children: .combine)
    }
}

struct AttachmentThumbnail: View {
    let attachment: MeetingAttachment
    var dark = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: attachment.symbol)
                .font(.title2)
                .accessibilityHidden(true)
            Spacer()
            Text(attachment.name)
                .font(.meetingDisplay(15, relativeTo: .body))
                .fontWeight(.medium)
                .lineLimit(2)
            Text(attachment.kind)
                .font(.meetingLabel(9))
                .tracking(1)
                .opacity(0.65)
        }
        .padding(16)
        .frame(width: 148, height: 150, alignment: .leading)
        .background(
            dark ? MeetingPalette.black : MeetingPalette.beige,
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .foregroundStyle(dark ? MeetingPalette.white : MeetingPalette.black)
    }
}

struct AudioPlayerPlaceholder: View {
    var dark = false

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "play.fill")
                .frame(width: 42, height: 42)
                .background(dark ? MeetingPalette.white : MeetingPalette.black, in: Circle())
                .foregroundStyle(dark ? MeetingPalette.black : MeetingPalette.white)
                .accessibilityLabel("Play meeting audio")
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 3) {
                    ForEach(0..<22, id: \.self) { index in
                        Capsule()
                            .frame(width: 2, height: CGFloat(8 + (index * 7) % 18))
                    }
                }
                HStack {
                    Text("00:00")
                    Spacer()
                    Text("42:18")
                }
                .font(.meetingLabel(9))
                .monospacedDigit()
            }
        }
        .padding(16)
        .background(
            dark ? MeetingPalette.inkSoft : MeetingPalette.beige.opacity(0.7),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
    }
}

struct WaveformPlaceholder: View {
    var color = MeetingPalette.black
    var barCount = 36

    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(0..<barCount, id: \.self) { index in
                Capsule()
                    .fill(color)
                    .frame(maxWidth: .infinity)
                    .frame(height: CGFloat(12 + (index * 17) % 54))
            }
        }
        .accessibilityLabel("Live audio waveform")
    }
}

struct RecordingControls: View {
    var compact = false
    var inverted = false

    var body: some View {
        HStack(spacing: compact ? 12 : 24) {
            Button("Pause", systemImage: "pause.fill") { }
                .labelStyle(.iconOnly)
                .font(compact ? .body : .title2)
                .frame(width: compact ? 48 : 64, height: compact ? 48 : 64)
                .background(inverted ? MeetingPalette.white : MeetingPalette.beige, in: Circle())
                .foregroundStyle(MeetingPalette.black)
            Button("End recording", systemImage: "stop.fill") { }
                .labelStyle(.iconOnly)
                .font(compact ? .body : .title2)
                .frame(width: compact ? 58 : 76, height: compact ? 58 : 76)
                .background(MeetingPalette.brown, in: Circle())
                .foregroundStyle(MeetingPalette.black)
        }
    }
}

struct SearchFieldMock: View {
    let query: String
    var dark = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").accessibilityHidden(true)
            Text(query.isEmpty ? "Search every meeting" : query)
                .foregroundStyle(query.isEmpty ? .secondary : (dark ? MeetingPalette.white : MeetingPalette.black))
            Spacer()
            if !query.isEmpty {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Clear search")
            }
        }
        .font(.meetingDisplay(17, relativeTo: .body))
        .padding(.horizontal, 18)
        .frame(height: 56)
        .background(
            dark ? MeetingPalette.inkSoft : MeetingPalette.beige.opacity(0.72),
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(query.isEmpty ? "Search meetings" : "Search meetings, query: \(query)")
    }
}

struct RecordAction: View {
    var compact = false

    var body: some View {
        Button { } label: {
            HStack {
                Circle()
                    .fill(MeetingPalette.black)
                    .frame(width: 12, height: 12)
                Text("Record Meeting")
                    .font(.meetingDisplay(compact ? 18 : 24, relativeTo: .title2))
                    .fontWeight(.medium)
                Spacer()
                Image(systemName: "arrow.up.right")
            }
            .padding(compact ? 16 : 22)
            .foregroundStyle(MeetingPalette.black)
            .background(MeetingPalette.brown, in: RoundedRectangle(cornerRadius: compact ? 22 : 30, style: .continuous))
        }
    }
}

// MARK: - Previews

#Preview("Outlined Icon Button", traits: .sizeThatFitsLayout) {
    OutlinedIconButton(title: "Search", systemImage: "magnifyingglass", action: { })
        .padding()
}

#Preview("Glass Icon Button", traits: .sizeThatFitsLayout) {
    GlassIconButton(title: "Back", systemImage: "chevron.backward", action: { })
        .padding()
}

#Preview("Glass Labeled Icon Button", traits: .sizeThatFitsLayout) {
    GlassLabeledIconButton(
        title: "Create new folder",
        systemImage: "folder.badge.plus",
        action: { }
    )
    .padding()
}

#Preview("Meeting Pin Button", traits: .sizeThatFitsLayout) {
    MeetingPinButton(isPinned: true, action: { })
        .padding()
}

#Preview("Meeting Delete Button", traits: .sizeThatFitsLayout) {
    MeetingDeleteButton(action: { })
        .padding()
}

#Preview("Meeting Canvas") {
    MeetingCanvas {
        VStack(alignment: .leading, spacing: 20) {
            EditorialHeader(
                eyebrow: "RECENT MEETING",
                title: MeetingMockData.recentMeetings[0].title,
                trailingSymbol: "waveform"
            )
            MeetingRow(meeting: MeetingMockData.recentMeetings[0])
        }
    }
    .frame(width: 390, height: 420)
}

#Preview("Editorial Header", traits: .sizeThatFitsLayout) {
    EditorialHeader(
        eyebrow: "MEETING NOTES",
        title: MeetingMockData.recentMeetings[0].title,
        trailingSymbol: "ellipsis"
    )
    .padding()
    .frame(width: 390)
}

#Preview("Rule Section Header", traits: .sizeThatFitsLayout) {
    RuleSectionHeader(index: "01", title: "Action Items", detail: "3 OPEN")
        .padding()
        .frame(width: 390)
}

#Preview("Meeting Row", traits: .sizeThatFitsLayout) {
    MeetingRow(meeting: MeetingMockData.recentMeetings[0], numbered: "01")
        .padding(.horizontal)
        .frame(width: 390)
}

#Preview("Meeting Card", traits: .sizeThatFitsLayout) {
    MeetingCard(meeting: MeetingMockData.recentMeetings[0])
        .padding()
        .frame(width: 390)
}

#Preview("Folder Card", traits: .sizeThatFitsLayout) {
    FolderCard(folder: MeetingMockData.folders[0], meetingCount: MeetingMockData.librarySnapshot.folderMeetingCount(id: MeetingMockData.folders[0].id))
        .padding()
        .frame(width: 320)
}

#Preview("Action Item Row", traits: .sizeThatFitsLayout) {
    ActionItemRow(item: MeetingMockData.actionItems[0])
        .padding()
        .frame(width: 390)
}

#Preview("Transcript Row", traits: .sizeThatFitsLayout) {
    TranscriptRow(segment: MeetingMockData.transcript[0])
        .padding(.horizontal)
        .frame(width: 390)
}

#Preview("Attachment Thumbnail", traits: .sizeThatFitsLayout) {
    AttachmentThumbnail(attachment: MeetingMockData.attachments[0])
        .padding()
}

#Preview("Audio Player Placeholder", traits: .sizeThatFitsLayout) {
    AudioPlayerPlaceholder()
        .padding()
        .frame(width: 390)
}

#Preview("Waveform Placeholder", traits: .sizeThatFitsLayout) {
    WaveformPlaceholder()
        .padding()
        .frame(width: 390, height: 100)
}

#Preview("Recording Controls", traits: .sizeThatFitsLayout) {
    RecordingControls()
        .padding()
}

#Preview("Search Field Mock", traits: .sizeThatFitsLayout) {
    SearchFieldMock(query: "local-first")
        .padding()
        .frame(width: 390)
}

#Preview("Record Action", traits: .sizeThatFitsLayout) {
    RecordAction()
        .padding()
        .frame(width: 390)
}
