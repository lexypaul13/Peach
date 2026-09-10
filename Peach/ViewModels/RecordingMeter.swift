import Foundation
import Observation

@MainActor protocol AudioLevelSampling: AnyObject {
    /// Average microphone power in dBFS, or nil when capture is inactive.
    func sampleAudioLevel() -> Float?
}

/// Ephemeral display state. Observed only by the small recording indicators.
@MainActor @Observable final class RecordingMeter {
    private(set) var levels = Array(repeating: Double.zero, count: 5)
    @ObservationIgnored private weak var source: (any AudioLevelSampling)?
    @ObservationIgnored private var observers = Set<UUID>()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var recording = false
    @ObservationIgnored private var smoothed = 0.0
    var isSampling: Bool { task != nil }

    init(source: (any AudioLevelSampling)?) { self.source = source }
    deinit { task?.cancel() }

    func setRecording(_ value: Bool) {
        recording = value
        reconcile()
    }

    func setVisible(_ id: UUID, _ visible: Bool) {
        if visible { observers.insert(id) } else { observers.remove(id) }
        reconcile()
    }

    private func reconcile() {
        guard recording, !observers.isEmpty, source != nil else {
            task?.cancel(); task = nil
            reset()
            return
        }
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                self?.sample()
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            }
        }
    }

    func sample() {
        guard recording, !observers.isEmpty, let power = source?.sampleAudioLevel(), power.isFinite else {
            reset(); return
        }
        let normalized = min(1, max(0, (Double(power) + 50) / 50))
        smoothed += (normalized - smoothed) * (normalized > smoothed ? 0.65 : 0.25)
        if smoothed < 0.005 { smoothed = 0 }
        levels = Array(levels.dropFirst()) + [smoothed]
    }

    private func reset() {
        smoothed = 0
        if levels.contains(where: { $0 != 0 }) { levels = Array(repeating: 0, count: 5) }
    }
}
