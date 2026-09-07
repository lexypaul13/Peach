import Foundation
import Testing
@testable import Peach

@MainActor struct MeetingSectionEditingTests {
    @Test func sectionEditsCommitAndFailedSavePreservesContent() {
        var rejectSave = false
        var saved = TestFixtures.snapshot()
        let repository = InMemoryMeetingLibraryRepository(snapshot: saved, save: {
            if rejectSave { throw CocoaError(.fileWriteOutOfSpace) }
            saved = $0
        })
        let id = TestFixtures.meetingID
        let actions = [MeetingActionItem(title: "Send draft", owner: "Alex", isComplete: true)]
        let transcript = [TranscriptSegment(speaker: "Alex", timestamp: "00:12", text: "I will send the draft.")]
        #expect(repository.updateSection(id: id, edit: .summary("Revised summary")))
        #expect(repository.updateSection(id: id, edit: .actions(actions)))
        #expect(repository.updateSection(id: id, edit: .transcript(transcript)))
        #expect(saved.meetings.first(where: { $0.id == id })?.summary == "Revised summary")
        #expect(saved.meetings.first(where: { $0.id == id })?.actionItems == actions)
        #expect(saved.meetings.first(where: { $0.id == id })?.transcript == transcript)
        rejectSave = true
        #expect(!repository.updateSection(id: id, edit: .summary("Unsaved change")))
        #expect(repository.snapshot == saved)
        #expect(repository.lastError != nil)
    }
}
