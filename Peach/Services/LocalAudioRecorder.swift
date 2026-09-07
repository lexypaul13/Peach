import AVFoundation
import Foundation

/// Finalizes a CAF segment at each pause. Recovery never appends to or truncates old audio.
@MainActor final class LocalAudioRecorder: NSObject, AVAudioRecorderDelegate {
    private let files: LocalFileStore
    private var recorder: AVAudioRecorder?
    private var observers: [NSObjectProtocol] = []
    private(set) var recoveryWarning: String?
    private(set) var fileNames: [String]
    private var completedDuration: TimeInterval
    var onLimitReached: (() -> Void)?
    static let maximumDuration: TimeInterval = 3600
    var onInterruption: ((String) -> Void)?
    var isRecording: Bool { recorder?.isRecording == true }
    var duration: TimeInterval { completedDuration + (recorder?.currentTime ?? 0) }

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
        observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] notification in
            let began = (notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            if began { Task { @MainActor [weak self] in self?.interrupt("Recording was interrupted. Tap Resume when you’re ready.") } }
        })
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
        NotificationCenter.default.post(name: .peachStopPlayback, object: nil)
        #if os(iOS) || os(visionOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .default)
        try session.setActive(true)
        #endif
        let name = UUID().uuidString + ".caf"
        let url = try files.url(for: name)
        do {
            let recorder = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 24_000.0,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false
            ])
            guard recorder.prepareToRecord() else { throw LocalStorageError.recordingFailed }
            #if os(iOS) || os(visionOS)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path)
            #endif
            // Persist the file reference before capture starts, making crash recovery possible.
            try willRecord(fileNames + [name])
            recorder.delegate = self
            guard recorder.record(forDuration: Self.maximumDuration - completedDuration) else { throw LocalStorageError.recordingFailed }
            self.recorder = recorder
            fileNames.append(name)
        } catch {
            try? files.remove([name])
            throw error
        }
    }
    func pause() {
        guard let recorder else { return }
        let elapsed = recorder.currentTime
        recorder.stop()
        completedDuration += elapsed
        self.recorder = nil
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
    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: (any Error)?) {
        let message = error?.localizedDescription ?? "Audio could not be saved. Check your available storage."
        Task { @MainActor [weak self] in self?.interrupt(message) }
    }
    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        let url = recorder.url
        if flag {
            Task { @MainActor [weak self] in
                guard let self, self.recorder?.url == url else { return }
                // Read finalized frames: currentTime can reset after the timed stop.
                if let audio = try? AVAudioFile(forReading: url) {
                    completedDuration += Double(audio.length) / audio.processingFormat.sampleRate
                }
                self.recorder = nil
                if completedDuration >= Self.maximumDuration - 0.5 { onLimitReached?() }
            }
        }
        if !flag { Task { @MainActor [weak self] in self?.interrupt("Recording stopped unexpectedly. The captured audio has been kept.") } }
    }
}
extension Notification.Name {
    static let peachStopPlayback = Notification.Name("Peach.stopPlayback")
}
