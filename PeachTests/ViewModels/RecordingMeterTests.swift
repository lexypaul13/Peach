import Foundation
import Testing
@testable import Peach

@MainActor private final class FakeAudioLevels: AudioLevelSampling {
    var power: Float? = -160
    func sampleAudioLevel() -> Float? { power }
}

@MainActor struct RecordingMeterTests {
    @Test func levelsTrackInputAndResetWhenCaptureEnds() throws {
        let input = FakeAudioLevels()
        let meter = RecordingMeter(source: input)
        let observer = UUID()
        meter.setRecording(true); meter.setVisible(observer, true)
        meter.sample()
        #expect(meter.levels == [0, 0, 0, 0, 0])
        input.power = -10
        for _ in 0..<5 { meter.sample() }
        #expect(meter.levels.allSatisfy { $0 > 0 && $0 <= 1 })
        let loud = try #require(meter.levels.last)
        input.power = -50; meter.sample()
        #expect(try #require(meter.levels.last) < loud)
        input.power = nil; meter.sample()
        #expect(meter.levels == [0, 0, 0, 0, 0])
        meter.setRecording(false)
        #expect(!meter.isSampling)
    }

    @Test func multipleViewsShareSamplingAndLastHiddenViewStopsIt() {
        let input = FakeAudioLevels()
        let meter = RecordingMeter(source: input)
        let first = UUID(); let second = UUID()
        meter.setRecording(true)
        #expect(!meter.isSampling)
        meter.setVisible(first, true); meter.setVisible(second, true)
        #expect(meter.isSampling)
        meter.setVisible(first, false)
        #expect(meter.isSampling)
        meter.setVisible(second, false)
        #expect(!meter.isSampling)
        meter.setVisible(first, true)
        #expect(meter.isSampling)
        meter.setRecording(false)
        #expect(!meter.isSampling)
    }

    @Test func pauseResumeAndCloseControlTheSharedMeter() {
        let input = FakeAudioLevels()
        let session = RecordingViewModel(levelSampler: input)
        session.meter.setVisible(UUID(), true)
        #expect(session.meter.isSampling)
        session.pause(); #expect(!session.meter.isSampling)
        session.resume(); #expect(session.meter.isSampling)
        session.close(); #expect(!session.meter.isSampling)
    }

    @Test func meteringDoesNotCheckpointTheDraftAndRejectsInvalidLevels() {
        let input = FakeAudioLevels()
        var saves = 0
        let session = RecordingViewModel(levelSampler: input, saveDraft: { _ in saves += 1 })
        session.meter.setVisible(UUID(), true)
        input.power = 20
        for _ in 0..<100 { session.meter.sample() }
        #expect(session.meter.levels.allSatisfy { $0 <= 1 })
        #expect(saves == 0)
        input.power = .nan
        session.meter.sample()
        #expect(session.meter.levels == [0, 0, 0, 0, 0])
        session.close()
    }
}
