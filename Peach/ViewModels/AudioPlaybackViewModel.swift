import AVFoundation
import Foundation
import Observation

@MainActor @Observable final class AudioPlaybackViewModel: NSObject, AVAudioPlayerDelegate {
    private(set) var isPlaying = false
    private(set) var errorMessage: String?
    private(set) var duration: TimeInterval = 0
    @ObservationIgnored private var urls: [URL] = []
    @ObservationIgnored private var durations: [TimeInterval] = []
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var index = 0
    @ObservationIgnored private var reachedEnd = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    var position: TimeInterval { reachedEnd ? duration : durations.prefix(index).reduce(0, +) + (player?.currentTime ?? 0) }
    func load(names: [String], files: LocalFileStore?) {
        stop()
        urls = []; durations = []; index = 0; reachedEnd = false; duration = 0; errorMessage = nil
        guard let files, !names.isEmpty else { return }
        do {
            urls = try names.map { try files.existingURL(for: $0) }
            durations = try urls.map { url in
                let file = try AVAudioFile(forReading: url)
                return Double(file.length) / file.processingFormat.sampleRate
            }
            duration = durations.reduce(0, +)
            guard duration > 0 else { throw LocalStorageError.invalidFile }
            try loadSegment(0)
            observers.append(NotificationCenter.default.addObserver(forName: .peachStopPlayback, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in self?.pause() }
            })
            #if os(iOS) || os(visionOS)
            observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.didBecomeInactiveNotification, object: nil, queue: .main) { [weak self] notification in
                let context = notification.userInfo?[AVAudioSession.deactivationContextKey] as? AVAudioSession.DeactivationContext
                guard context?.source != .app else { return }
                Task { @MainActor [weak self] in self?.pause() }
            })
            // Playback stays paused until the user taps Play, even if resumption is recommended.
            observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] notification in
                let removed = (notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
                if removed { Task { @MainActor [weak self] in self?.pause() } }
            })
            #endif
        } catch { errorMessage = "This recording couldn’t be opened. \(error.localizedDescription)" }
    }
    private func loadSegment(_ index: Int) throws {
        self.index = index
        player = try AVAudioPlayer(contentsOf: urls[index])
        player?.delegate = self
        player?.prepareToPlay()
    }
    func toggle() {
        if isPlaying { pause(); return }
        guard player != nil, errorMessage == nil else { return }
        do {
            #if os(iOS) || os(visionOS)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio)
            try session.setActive(true)
            #endif
            if position >= duration - 0.05 { seek(to: 0) }
            guard self.player?.play() == true else { throw LocalStorageError.invalidFile }
            isPlaying = true
        } catch { errorMessage = error.localizedDescription }
    }
    func pause() { player?.pause(); isPlaying = false }
    func seek(to position: TimeInterval) {
        guard !urls.isEmpty else { return }
        reachedEnd = false
        let shouldPlay = isPlaying
        let target = min(max(0, position), duration)
        var start: TimeInterval = 0
        do {
            for candidate in durations.indices {
                if target <= start + durations[candidate] || candidate == durations.count - 1 {
                    if candidate != index { try loadSegment(candidate) }
                    player?.currentTime = target - start
                    if shouldPlay { isPlaying = player?.play() == true }
                    return
                }
                start += durations[candidate]
            }
        } catch { errorMessage = error.localizedDescription; pause() }
    }
    func stop() {
        player?.stop(); player = nil; isPlaying = false
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
    }
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let finishedURL = player.url
        Task { @MainActor [weak self] in
            guard let self, self.player?.url == finishedURL else { return }
            guard flag else { errorMessage = "Playback stopped because this recording could not be read."; pause(); return }
            if index + 1 < urls.count {
                do { try loadSegment(index + 1); isPlaying = self.player?.play() == true }
                catch { errorMessage = error.localizedDescription; pause() }
            } else { isPlaying = false; reachedEnd = true }
        }
    }
    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        let message = error?.localizedDescription ?? "The audio file could not be read."
        Task { @MainActor [weak self] in self?.errorMessage = message; self?.pause() }
    }
}
