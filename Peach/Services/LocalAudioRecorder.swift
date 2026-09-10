import AVFoundation
import Foundation

/// Finalizes a CAF segment at each pause. Recovery never appends to or truncates old audio.
@MainActor final class LocalAudioRecorder: NSObject, AVAudioRecorderDelegate, AudioLevelSampling {
    private let files: LocalFileStore
    private var recorder: AVAudioRecorder?
    private var captureMonitor: Task<Void, Never>?
    private var observers: [NSObjectProtocol] = []
    private(set) var recoveryWarning: String?
    private(set) var fileNames: [String]
    private var completedDuration: TimeInterval
    var onLimitReached: (() -> Void)?
    static let maximumDuration: TimeInterval = 3600
    var onInterruption: ((String) -> Void)?
    var isRecording: Bool { recorder?.isRecording == true }
    var duration: TimeInterval { completedDuration + (recorder?.currentTime ?? 0) }

    func sampleAudioLevel() -> Float? {
        guard let recorder, recorder.isRecording else { return nil }
        recorder.updateMeters()
        return recorder.averagePower(forChannel: 0)
    }

    init(files: LocalFileStore, existingFiles: [String] = []) throws {
        self.files = files
        self.fileNames = existingFiles
        completedDuration = 0
        super.init()
        // Read the frames actually present on disk, never wall-clock time since a crash.
        for name in existingFiles {
            do {
                let audio = try AVAudioFile(forReading: files.existingURL(for: name))
                completedDuration += Double(audio.length) / audio.processingFormat.sampleRate
            } catch {
                recoveryWarning = "Some audio segments could not be read. Your notes and file references have been kept. \(error.localizedDescription)"
            }
        }
        #if os(iOS) || os(visionOS)
        observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.didBecomeInactiveNotification, object: nil, queue: .main) { [weak self] notification in
            let context = notification.userInfo?[AVAudioSession.deactivationContextKey] as? AVAudioSession.DeactivationContext
            // Our own pause deactivates the session too; it is not an interruption.
            guard context?.source != .app else { return }
            Task { @MainActor [weak self] in self?.interrupt("Recording was interrupted. Tap Resume when you’re ready.") }
        })
        // Resumption recommendations do not restart capture: the user explicitly taps Resume.
        observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] notification in
            let removed = (notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            if removed { Task { @MainActor [weak self] in self?.interrupt("The microphone connection changed. Check your microphone, then tap Resume.") } }
        })
        observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.interrupt("Audio services restarted. Tap Resume to continue in a new audio segment.") }
        })
        #endif
    }
    static func requestPermission() async -> Bool {
        #if os(iOS) || os(visionOS)
        return await AVAudioApplication.requestRecordPermission()
        #else
        return await AVCaptureDevice.requestAccess(for: .audio)
        #endif
    }
    func start(willRecord: ([String]) throws -> Void) throws {
        guard !isRecording else { return }
        guard duration < Self.maximumDuration else { throw AIError.message("This recording has reached the one-hour limit. Save it and start another recording.") }
        let name = UUID().uuidString + ".caf"
        let url = try files.url(for: name)
        NotificationCenter.default.post(name: .peachStopPlayback, object: nil)
        #if os(iOS) || os(visionOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .default)
        try session.setActive(true)
        #endif
        do {
            let recorder = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 24_000.0,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false
            ])
            recorder.isMeteringEnabled = true
            guard recorder.prepareToRecord() else { throw LocalStorageError.recordingFailed }
            #if os(iOS) || os(visionOS)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path)
            #endif
            // Persist the file reference before capture starts, making crash recovery possible.
            try willRecord(fileNames + [name])
            recorder.delegate = self
            let initialBytes = try Self.fileBytes(at: url)
            guard recorder.record(forDuration: Self.maximumDuration - completedDuration) else { throw LocalStorageError.recordingFailed }
            self.recorder = recorder
            fileNames.append(name)
            monitorCapture(url: url, initialBytes: initialBytes)
        } catch {
            try? files.remove([name])
            deactivateSession()
            throw error
        }
    }
    func pause() {
        captureMonitor?.cancel()
        captureMonitor = nil
        guard let recorder else { return }
        let elapsed = recorder.currentTime
        recorder.stop()
        // The device clock can advance even when the audio service delivers no samples.
        if let audio = try? AVAudioFile(forReading: recorder.url) {
            completedDuration += Double(audio.length) / audio.processingFormat.sampleRate
        } else {
            completedDuration += elapsed
        }
        self.recorder = nil
        deactivateSession()
    }
    private func deactivateSession() {
        #if os(iOS) || os(visionOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }
    func close() {
        pause()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
    }
    private func interrupt(_ message: String) {
        guard recorder != nil else { return }
        pause()
        onInterruption?(message)
    }
    private static func fileBytes(at url: URL) throws -> Int64 {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes[.size] as? NSNumber)?.int64Value ?? 0
    }
    private func monitorCapture(url: URL, initialBytes: Int64) {
        captureMonitor?.cancel()
        captureMonitor = Task { [weak self] in
            let clock = ContinuousClock()
            let started = clock.now
            var health = RecordingCaptureHealth(initialBytes: initialBytes)
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                guard let self, self.recorder?.url == url else { return }
                do {
                    let elapsed = started.duration(to: clock.now).components
                    let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
                    if try health.isStalled(bytes: Self.fileBytes(at: url), elapsed: seconds) {
                        self.interrupt("No audio is reaching the recording. Your notes and any captured audio are safe. Check your microphone, then tap Resume recording. If this continues, try Voice Memos and restart your iPhone.")
                        return
                    }
                } catch {
                    self.interrupt("The recording file could not be checked. Your notes and captured audio are safe. Check available storage, then tap Resume recording.")
                    return
                }
            }
        }
    }
    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: (any Error)?) {
        let message = error?.localizedDescription ?? "Audio could not be saved. Check your available storage."
        let url = recorder.url
        Task { @MainActor [weak self] in
            guard let self, self.recorder?.url == url else { return }
            self.interrupt(message)
        }
    }
    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        let url = recorder.url
        if flag {
            Task { @MainActor [weak self] in
                guard let self, self.recorder?.url == url else { return }
                captureMonitor?.cancel()
                captureMonitor = nil
                // Read finalized frames: currentTime can reset after the timed stop.
                if let audio = try? AVAudioFile(forReading: url) {
                    completedDuration += Double(audio.length) / audio.processingFormat.sampleRate
                }
                self.recorder = nil
                deactivateSession()
                if completedDuration >= Self.maximumDuration - 0.5 { onLimitReached?() }
                else { onInterruption?("Recording stopped unexpectedly. Your notes and captured audio are safe. Tap Resume recording to continue.") }
            }
        }
        if !flag {
            Task { @MainActor [weak self] in
                guard let self, self.recorder?.url == url else { return }
                self.interrupt("Recording stopped unexpectedly. The captured audio has been kept.")
            }
        }
    }
}
extension Notification.Name {
    static let peachStopPlayback = Notification.Name("Peach.stopPlayback")
}
