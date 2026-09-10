import Foundation
import Testing
@testable import Peach

@MainActor
struct RecordingViewModelTests {
    @Test
    func captureFailureSurvivesRoutineCheckpoints() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let audio = try LocalAudioRecorder(files: LocalFileStore(root: root))
        let session = RecordingViewModel(startsPaused: true, audio: audio, saveDraft: { _ in })
        defer { session.close() }
        audio.onInterruption?("No audio is reaching the recording.")
        #expect(session.isPaused)
        #expect(!session.needsSaveRetry)
        #expect(session.checkpoint())
        #expect(session.errorMessage == "No audio is reaching the recording.")
    }

    @Test
    func draftSaveFailureTakesPriorityAndCanBeRetried() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let audio = try LocalAudioRecorder(files: LocalFileStore(root: root))
        var failSave = true
        let session = RecordingViewModel(startsPaused: true, audio: audio, saveDraft: { _ in
            if failSave { throw LocalStorageError.invalidFile }
        })
        defer { session.close() }
        audio.onInterruption?("No audio is reaching the recording.")
        #expect(session.needsSaveRetry)
        #expect(session.errorMessage?.contains("Couldn’t save") == true)
        failSave = false
        #expect(session.checkpoint())
        #expect(!session.needsSaveRetry)
        #expect(session.errorMessage == nil)
    }

    @Test
    func timerPausesAndResumesUsingInjectedClock() {
        let clock = MutableDateProvider()
        let viewModel = RecordingViewModel(dateProvider: clock)

        clock.advance(by: 12)
        #expect(viewModel.elapsed() == 12)

        viewModel.pause()
        clock.advance(by: 30)
        #expect(viewModel.elapsed() == 12)
        #expect(viewModel.isPaused)

        viewModel.resume()
        clock.advance(by: 8)
        #expect(viewModel.elapsed() == 20)
        #expect(viewModel.isPaused == false)
    }

    @Test
    func startedAtRemainsStableWhileTimerChangesState() {
        let clock = MutableDateProvider()
        let viewModel = RecordingViewModel(dateProvider: clock)
        let originalStart = viewModel.startedAt

        clock.advance(by: 12)
        viewModel.pause()
        clock.advance(by: 30)
        viewModel.resume()
        clock.advance(by: 8)

        #expect(viewModel.startedAt == originalStart)
        #expect(viewModel.elapsed() == 20)
    }

    @Test
    func pauseAndResumeAreIdempotent() {
        let clock = MutableDateProvider()
        let viewModel = RecordingViewModel(dateProvider: clock)

        clock.advance(by: 5)
        viewModel.pause()
        viewModel.pause()
        clock.advance(by: 10)
        viewModel.resume()
        viewModel.resume()
        clock.advance(by: 5)

        #expect(viewModel.elapsed() == 10)
    }

    @Test
    func attachmentTogglePreventsDuplicatesAndSupportsRemoval() {
        let attachment = MeetingAttachment(
            id: UUID(uuidString: "DDDDDDDD-DDDD-DDDD-DDDD-DDDDDDDDDDDD")!,
            name: "Roadmap.pdf",
            kind: "PDF",
            symbol: "doc"
        )
        let viewModel = RecordingViewModel(startsPaused: true)

        viewModel.toggleAttachment(attachment)
        #expect(viewModel.attachments == [attachment])

        viewModel.toggleAttachment(attachment)
        #expect(viewModel.attachments.isEmpty)

        viewModel.toggleAttachment(attachment)
        viewModel.removeAttachment(attachment.id)
        #expect(viewModel.attachments.isEmpty)
    }
}
