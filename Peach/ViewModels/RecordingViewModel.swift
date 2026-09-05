import Foundation
import Observation

@MainActor
@Observable
final class RecordingViewModel: Identifiable {
    let id: UUID
    let startedAt: Date
    var title: String
    var notes: String
    private(set) var attachments: [MeetingAttachment]
    private(set) var accumulatedDuration: TimeInterval
    private(set) var runningSince: Date?

    @ObservationIgnored private let dateProvider: any DateProviding

    var isPaused: Bool { runningSince == nil }

    init(
        id: UUID = UUID(),
        title: String = "Untitled meeting",
        notes: String = "",
        attachments: [MeetingAttachment] = [],
        accumulatedDuration: TimeInterval = 0,
        startsPaused: Bool = false,
        startedAt: Date? = nil,
        dateProvider: (any DateProviding)? = nil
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
        runningSince = startsPaused ? nil : currentDate
    }

    func elapsed(at date: Date) -> TimeInterval {
        max(0, accumulatedDuration + (runningSince.map { date.timeIntervalSince($0) } ?? 0))
    }

    func elapsed() -> TimeInterval {
        elapsed(at: dateProvider.now)
    }

    func pause(at date: Date? = nil) {
        guard let runningSince else { return }
        let currentDate = date ?? dateProvider.now
        accumulatedDuration += max(0, currentDate.timeIntervalSince(runningSince))
        self.runningSince = nil
    }

    func resume(at date: Date? = nil) {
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

    func toggleAttachment(_ attachment: MeetingAttachment) {
        if attachments.contains(where: { $0.id == attachment.id }) {
            attachments.removeAll { $0.id == attachment.id }
        } else {
            attachments.append(attachment)
        }
    }

    func removeAttachment(_ id: UUID) {
        attachments.removeAll { $0.id == id }
    }
}
