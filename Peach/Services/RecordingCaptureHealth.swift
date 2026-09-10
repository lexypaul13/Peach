import Foundation

/// Detects missing PCM delivery, not quiet input: recorded silence still grows the file.
nonisolated struct RecordingCaptureHealth {
    static let stallInterval: TimeInterval = 10
    private var lastBytes: Int64
    private var lastProgress: TimeInterval = 0

    init(initialBytes: Int64) { lastBytes = initialBytes }

    mutating func isStalled(bytes: Int64, elapsed: TimeInterval) -> Bool {
        if bytes > lastBytes {
            lastBytes = bytes
            lastProgress = elapsed
        }
        return elapsed - lastProgress >= Self.stallInterval
    }
}
