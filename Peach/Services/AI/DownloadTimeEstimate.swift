import Foundation

/// Estimates only the current transfer. Verification and other components are excluded.
nonisolated struct DownloadTimeEstimate {
    private var start: TimeInterval?
    private var baseline = 0.0
    private var latest = 0.0
    private var lastSample: TimeInterval?
    private(set) var remaining: TimeInterval?

    mutating func reset() { self = Self() }

    func remaining(at time: TimeInterval) -> TimeInterval? {
        guard let lastSample, time - lastSample < 10 else { return nil }
        return remaining
    }

    mutating func record(_ fraction: Double, at time: TimeInterval) {
        guard fraction.isFinite, (0...1).contains(fraction) else { return }
        lastSample = time
        if start == nil || fraction < latest {
            start = time; baseline = fraction; latest = fraction; remaining = nil
            return
        }
        latest = fraction
        let elapsed = time - (start ?? time)
        let transferred = fraction - baseline
        guard elapsed >= 4, transferred >= 0.005, fraction < 1 else {
            remaining = nil
            return
        }
        remaining = (1 - fraction) * elapsed / transferred
    }
}
