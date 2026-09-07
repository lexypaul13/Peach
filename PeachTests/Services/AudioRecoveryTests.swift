import AVFoundation
import Foundation
import Testing
@testable import Peach

@MainActor struct AudioRecoveryTests {
    @Test func recoveryUsesSavedFramesAndClosingPreventsDraftResurrection() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let files = try LocalFileStore(root: root)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = try files.url(for: "segment.caf")
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 24_000, channels: 1))
        do {
            let file = try AVAudioFile(forWriting: url, settings: format.settings)
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 24_000))
            buffer.frameLength = 24_000
            try file.write(from: buffer)
        }
        let audio = try LocalAudioRecorder(files: files, existingFiles: ["segment.caf"])
        #expect(abs(audio.duration - 1) < 0.01)
        var saves = 0
        let recording = RecordingViewModel(accumulatedDuration: 999, startsPaused: true, audio: audio, saveDraft: { _ in saves += 1 })
        #expect(abs(recording.elapsed() - 1) < 0.01)
        #expect(recording.checkpoint())
        #expect(saves == 1)
        recording.close()
        recording.checkpoint()
        #expect(saves == 1)
    }
}
