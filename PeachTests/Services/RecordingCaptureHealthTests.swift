import Foundation
import Testing
@testable import Peach

struct RecordingCaptureHealthTests {
    @Test func advancingClockWithOnlyAFileHeaderFails() {
        var health = RecordingCaptureHealth(initialBytes: 4096)
        let states = [health.isStalled(bytes: 4096, elapsed: 2),
                      health.isStalled(bytes: 4096, elapsed: 9.9),
                      health.isStalled(bytes: 4096, elapsed: 10)]
        #expect(states == [false, false, true])
    }

    @Test func recordedSilenceIsHealthy() {
        var health = RecordingCaptureHealth(initialBytes: 4096)
        // PCM silence has the same byte count as speech; no level threshold is used.
        for seconds in stride(from: 2, through: 120, by: 2) {
            let stalled = health.isStalled(bytes: 4096 + Int64(seconds * 48_000), elapsed: Double(seconds))
            #expect(!stalled)
        }
    }

    @Test func stalledInputAfterSuccessfulCaptureFails() {
        var health = RecordingCaptureHealth(initialBytes: 4096)
        let states = [health.isStalled(bytes: 100_096, elapsed: 2),
                      health.isStalled(bytes: 100_096, elapsed: 10),
                      health.isStalled(bytes: 100_096, elapsed: 12)]
        #expect(states == [false, false, true])
    }

    @Test func newSegmentStartsWithItsOwnGracePeriod() {
        var old = RecordingCaptureHealth(initialBytes: 4096)
        let stalled = old.isStalled(bytes: 4096, elapsed: 20)
        #expect(stalled)
        var resumed = RecordingCaptureHealth(initialBytes: 4096)
        let states = [resumed.isStalled(bytes: 4096, elapsed: 2),
                      resumed.isStalled(bytes: 100_096, elapsed: 4)]
        #expect(states == [false, false])
    }
}
