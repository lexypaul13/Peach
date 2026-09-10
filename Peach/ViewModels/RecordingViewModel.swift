import Foundation
import Observation

@MainActor
@Observable
final class RecordingViewModel: Identifiable {
    let id: UUID
    let startedAt: Date
    var title: String { didSet { scheduleCheckpoint() } }
    var notes: String { didSet { scheduleCheckpoint() } }
    private(set) var attachments: [MeetingAttachment]
    private(set) var accumulatedDuration: TimeInterval
    private(set) var runningSince: Date? {
        didSet { meter.setRecording(runningSince != nil) }
    }
    let meter: RecordingMeter

    private(set) var errorMessage: String?
    private(set) var needsSaveRetry = false
    private(set) var isStarting = false
    @ObservationIgnored private var isClosed = false
    @ObservationIgnored private var audio: LocalAudioRecorder?
    @ObservationIgnored private var saveDraft: ((RecordingDraft) throws -> Void)?
    @ObservationIgnored private var checkpointTask: Task<Void, Never>?
    @ObservationIgnored private var timerTask: Task<Void, Never>?
    @ObservationIgnored private var startTask: Task<Void, Never>?
    @ObservationIgnored private let dateProvider: any DateProviding

    var onLimitReached: (() -> Void)?
    var isPaused: Bool { runningSince == nil }

    init(
        id: UUID = UUID(),
        title: String = "Untitled meeting",
        notes: String = "",
        attachments: [MeetingAttachment] = [],
        accumulatedDuration: TimeInterval = 0,
        startsPaused: Bool = false,
        startedAt: Date? = nil,
        dateProvider: (any DateProviding)? = nil,
        audio: LocalAudioRecorder? = nil,
        levelSampler: (any AudioLevelSampling)? = nil,
        saveDraft: ((RecordingDraft) throws -> Void)? = nil
    ) {
        let dateProvider = dateProvider ?? SystemDateProvider()
        let currentDate = dateProvider.now
        self.id = id
        self.startedAt = startedAt ?? currentDate
        self.title = title
        self.notes = notes
        self.attachments = attachments
        self.accumulatedDuration = accumulatedDuration
        self.dateProvider = dateProvider
        self.audio = audio
        meter = RecordingMeter(source: levelSampler ?? audio)
        self.saveDraft = saveDraft
        runningSince = startsPaused ? nil : currentDate
        meter.setRecording(runningSince != nil)
        audio?.onInterruption = { [weak self] message in
            guard let self else { return }
            self.accumulatedDuration = self.audio?.duration ?? self.accumulatedDuration
            runningSince = nil
            guard checkpoint(preserveError: true) else { return }
            errorMessage = message
            needsSaveRetry = false
        }
        audio?.onLimitReached = { [weak self] in
            guard let self else { return }
            self.accumulatedDuration = self.audio?.duration ?? 3600
            runningSince = nil
            if checkpoint() { onLimitReached?() }
        }
        if audio != nil {
            timerTask = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .seconds(5)) } catch { return }
                    guard let self else { return }
                    if !isPaused { _ = checkpoint() }
                }
            }
        }
    }

    func elapsed(at date: Date) -> TimeInterval {
        if let audio { return audio.duration }
        return max(0, accumulatedDuration + (runningSince.map { date.timeIntervalSince($0) } ?? 0))
    }

    func elapsed() -> TimeInterval {
        elapsed(at: dateProvider.now)
    }

    func pause(at date: Date? = nil) {
        if let audio {
            startTask?.cancel()
            audio.pause()
            accumulatedDuration = audio.duration
            runningSince = nil
            _ = checkpoint()
            return
        }
        guard let runningSince else { return }
        let currentDate = date ?? dateProvider.now
        accumulatedDuration += max(0, currentDate.timeIntervalSince(runningSince))
        self.runningSince = nil
    }

    func resume(at date: Date? = nil) {
        if let audio {
            guard !audio.isRecording, !isStarting else { return }
            isStarting = true
            startTask = Task { [weak self] in
                guard let self else { return }
                defer { isStarting = false }
                guard await LocalAudioRecorder.requestPermission() else {
                    errorMessage = LocalStorageError.microphoneDenied.localizedDescription
                    needsSaveRetry = false
                    return
                }
                guard !Task.isCancelled else { return }
                do {
                    try audio.start { names in
                        var draft = self.draft
                        draft.audioFileNames = names
                        try self.saveDraft?(draft)
                    }
                    runningSince = dateProvider.now
                    errorMessage = nil
                    needsSaveRetry = false
                } catch {
                    runningSince = nil
                    errorMessage = error.localizedDescription
                    needsSaveRetry = false
                    // Restore the draft reference if preparing a new segment failed.
                    _ = checkpoint(preserveError: true)
                }
            }
            return
        }
        guard runningSince == nil else { return }
        runningSince = date ?? dateProvider.now
    }

    func togglePause(at date: Date? = nil) {
        if isPaused {
            resume(at: date)
        } else {
            pause(at: date)
        }
    }

    var draft: RecordingDraft {
        RecordingDraft(id: id, startedAt: startedAt, title: title, notes: notes, attachments: attachments,
                       audioFileNames: audio?.fileNames ?? [], duration: elapsed())
    }
    @discardableResult
    func checkpoint(preserveError: Bool = false) -> Bool {
        guard !isClosed else { return true }
        checkpointTask?.cancel()
        do {
            try saveDraft?(draft)
            // Routine checkpoints must not dismiss an unresolved capture failure.
            if !preserveError, needsSaveRetry {
                errorMessage = nil
                needsSaveRetry = false
            }
            return true
        } catch {
            audio?.pause()
            runningSince = nil
            errorMessage = "Couldn’t save the recording draft. \(error.localizedDescription) Your input is still here; tap Retry save."
            needsSaveRetry = true
            return false
        }
    }
    func close() {
        isClosed = true
        meter.setRecording(false)
        startTask?.cancel()
        timerTask?.cancel()
        checkpointTask?.cancel()
        audio?.close()
    }
    private func scheduleCheckpoint() {
        guard saveDraft != nil, !isClosed else { return }
        checkpointTask?.cancel()
        checkpointTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            _ = self?.checkpoint()
        }
    }

    func toggleAttachment(_ attachment: MeetingAttachment) {
        if attachments.contains(where: { $0.id == attachment.id }) {
            attachments.removeAll { $0.id == attachment.id }
        } else {
            attachments.append(attachment)
        }
        _ = checkpoint()
    }

    func removeAttachment(_ id: UUID) {
        attachments.removeAll { $0.id == id }
        _ = checkpoint()
    }
}
