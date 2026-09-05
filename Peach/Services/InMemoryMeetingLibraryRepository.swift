import Foundation

@MainActor
final class InMemoryMeetingLibraryRepository: MeetingLibraryRepositoryProtocol {
    private(set) var snapshot: MeetingLibrarySnapshot
    private(set) var lastError: LibraryOperationError?
    private let now: () -> Date
    private var pendingUndo: (action: LibraryUndoAction, change: UndoChange)?
    private enum UndoChange {
        case membership(meetingID: UUID, previous: UUID?, expected: UUID?)
        case deletedMeeting(UUID)
        case deletedFolder(MeetingFolder, Int, Set<UUID>)
    }
    var undoAction: LibraryUndoAction? {
        guard let pendingUndo, pendingUndo.action.expiresAt > now() else { return nil }
        return pendingUndo.action
    }

    init(snapshot: MeetingLibrarySnapshot? = nil, now: @escaping () -> Date = Date.init) {
        self.snapshot = snapshot ?? .empty
        self.now = now
        // Folder order deterministically resolves legacy overlapping memberships.
        var assigned = Set<UUID>()
        let active = Set(self.snapshot.meetings.map(\.id))
        var contents: [UUID: Set<UUID>] = [:]
        for folder in self.snapshot.folders {
            let members = (self.snapshot.folderContents[folder.id] ?? []).intersection(active).subtracting(assigned)
            contents[folder.id] = members
            assigned.formUnion(members)
        }
        self.snapshot.folderContents = contents
        for meeting in self.snapshot.recentlyDeleted where self.snapshot.deletionMetadata[meeting.id] == nil {
            self.snapshot.deletionMetadata[meeting.id] = MeetingDeletionMetadata(deletedAt: now(), originalFolderID: nil)
        }
        purgeExpiredMeetings()
    }

    private func fail(_ error: LibraryOperationError) -> Bool { lastError = error; return false }
    private func folderID(for meetingID: UUID) -> UUID? {
        snapshot.folders.first { snapshot.folderContents[$0.id]?.contains(meetingID) == true }?.id
    }
    private func assign(_ meetingID: UUID, to folderID: UUID?) {
        for id in Array(snapshot.folderContents.keys) { snapshot.folderContents[id]?.remove(meetingID) }
        if let folderID, snapshot.folders.contains(where: { $0.id == folderID }) {
            snapshot.folderContents[folderID, default: []].insert(meetingID)
        }
    }
    private func recordUndo(_ change: UndoChange, message: String) {
        pendingUndo = (LibraryUndoAction(id: UUID(), message: message, expiresAt: now().addingTimeInterval(8)), change)
    }
    func insertMeeting(_ meeting: Meeting) {
        lastError = nil
        guard !snapshot.meetings.contains(where: { $0.id == meeting.id }),
              !snapshot.recentlyDeleted.contains(where: { $0.id == meeting.id }) else { _ = fail(.duplicateMeeting); return }
        snapshot.meetings.insert(meeting, at: 0)
    }
    func renameMeeting(id: UUID, title: String) -> Bool {
        lastError = nil
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return fail(.blankMeetingTitle) }
        guard let index = snapshot.meetings.firstIndex(where: { $0.id == id }) else { return fail(.meetingNotFound) }
        snapshot.meetings[index].title = title
        return true
    }
    func togglePin(id: UUID) -> Bool {
        lastError = nil
        guard let index = snapshot.meetings.firstIndex(where: { $0.id == id }) else { return fail(.meetingNotFound) }
        snapshot.meetings[index].isPinned.toggle()
        return true
    }
    func deleteMeeting(id: UUID) -> Meeting? {
        lastError = nil
        guard let index = snapshot.meetings.firstIndex(where: { $0.id == id }) else { _ = fail(.meetingNotFound); return nil }
        let meeting = snapshot.meetings.remove(at: index)
        snapshot.deletionMetadata[id] = MeetingDeletionMetadata(deletedAt: now(), originalFolderID: folderID(for: id))
        snapshot.recentlyDeleted.insert(meeting, at: 0)
        assign(id, to: nil)
        recordUndo(.deletedMeeting(id), message: "Meeting deleted")
        return meeting
    }
    func addAttachment(_ attachment: MeetingAttachment, to meetingID: UUID) -> Bool {
        lastError = nil
        guard let index = snapshot.meetings.firstIndex(where: { $0.id == meetingID }) else { return fail(.meetingNotFound) }
        guard !snapshot.meetings[index].attachments.contains(where: { $0.id == attachment.id }) else { return fail(.duplicateAttachment) }
        snapshot.meetings[index].attachments.append(attachment)
        return true
    }
    private func validFolderName(_ name: String, excluding id: UUID? = nil) -> Bool {
        guard !name.isEmpty else { return fail(.blankFolderName) }
        guard !snapshot.folders.contains(where: { $0.id != id && $0.name.caseInsensitiveCompare(name) == .orderedSame }) else { return fail(.duplicateFolderName) }
        return true
    }
    func createFolder(name: String, detail: String, accent: FolderAccent) -> MeetingFolder? {
        lastError = nil
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard validFolderName(name) else { return nil }
        let detail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        let folder = MeetingFolder(name: name, detail: detail.isEmpty ? "NEW FOLDER" : detail, accent: accent)
        snapshot.folders.insert(folder, at: 0)
        snapshot.folderContents[folder.id] = []
        return folder
    }
    func renameFolder(id: UUID, name: String) -> Bool {
        lastError = nil
        guard let index = snapshot.folders.firstIndex(where: { $0.id == id }) else { return fail(.folderNotFound) }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard validFolderName(name, excluding: id) else { return false }
        snapshot.folders[index].name = name
        return true
    }
    func deleteFolder(id: UUID) -> Bool {
        lastError = nil
        guard let index = snapshot.folders.firstIndex(where: { $0.id == id }) else { return fail(.folderNotFound) }
        let folder = snapshot.folders.remove(at: index)
        let members = snapshot.folderContents.removeValue(forKey: id) ?? []
        recordUndo(.deletedFolder(folder, index, members), message: "Folder deleted; meetings kept")
        return true
    }
    func moveMeeting(id: UUID, to folderID: UUID) -> Bool {
        lastError = nil
        guard snapshot.meetings.contains(where: { $0.id == id }) else { return fail(.meetingNotFound) }
        guard snapshot.folders.contains(where: { $0.id == folderID }) else { return fail(.folderNotFound) }
        let previous = self.folderID(for: id)
        guard previous != folderID else { return true }
        assign(id, to: folderID)
        recordUndo(.membership(meetingID: id, previous: previous, expected: folderID), message: "Meeting moved")
        return true
    }
    func removeMeeting(id: UUID, from folderID: UUID) -> Bool {
        lastError = nil
        guard snapshot.folderContents[folderID]?.contains(id) == true else { return fail(.membershipNotFound) }
        assign(id, to: nil)
        recordUndo(.membership(meetingID: id, previous: folderID, expected: nil), message: "Meeting removed from folder")
        return true
    }
    func restoreMeeting(id: UUID) -> Bool {
        purgeExpiredMeetings()
        lastError = nil
        guard let index = snapshot.recentlyDeleted.firstIndex(where: { $0.id == id }) else { return fail(.meetingNotFound) }
        let meeting = snapshot.recentlyDeleted.remove(at: index)
        let metadata = snapshot.deletionMetadata.removeValue(forKey: id)
        snapshot.meetings.insert(meeting, at: 0)
        assign(id, to: metadata?.originalFolderID)
        if case let .deletedMeeting(deletedID)? = pendingUndo?.change, deletedID == id { pendingUndo = nil }
        return true
    }
    func permanentlyDeleteMeeting(id: UUID) -> Bool {
        lastError = nil
        guard snapshot.recentlyDeleted.contains(where: { $0.id == id }) else { return fail(.meetingNotFound) }
        snapshot.recentlyDeleted.removeAll { $0.id == id }
        snapshot.deletionMetadata[id] = nil
        if case let .deletedMeeting(deletedID)? = pendingUndo?.change, deletedID == id { pendingUndo = nil }
        return true
    }
    func purgeExpiredMeetings() {
        let cutoff = now().addingTimeInterval(-30 * 24 * 60 * 60)
        let expired = Set(snapshot.deletionMetadata.filter { $0.value.deletedAt <= cutoff }.map(\.key))
        snapshot.recentlyDeleted.removeAll { expired.contains($0.id) }
        for id in expired { snapshot.deletionMetadata[id] = nil }
        if let pendingUndo, pendingUndo.action.expiresAt <= now() { self.pendingUndo = nil }
    }
    func undoLastOperation() -> Bool {
        lastError = nil
        guard undoAction != nil, let change = pendingUndo?.change else { return fail(.undoUnavailable) }
        switch change {
        case let .membership(id, previous, expected):
            guard snapshot.meetings.contains(where: { $0.id == id }), folderID(for: id) == expected else { return fail(.undoConflict) }
            assign(id, to: previous)
        case let .deletedMeeting(id):
            guard restoreMeeting(id: id) else { return false }
        case let .deletedFolder(folder, index, members):
            guard !snapshot.folders.contains(where: { $0.id == folder.id || $0.name.caseInsensitiveCompare(folder.name) == .orderedSame }) else { return fail(.undoConflict) }
            snapshot.folders.insert(folder, at: min(index, snapshot.folders.count))
            snapshot.folderContents[folder.id] = []
            for id in members where snapshot.meetings.contains(where: { $0.id == id }) && folderID(for: id) == nil {
                assign(id, to: folder.id)
            }
        }
        pendingUndo = nil
        return true
    }
}
