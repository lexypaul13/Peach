import Foundation

@MainActor
final class InMemoryMeetingLibraryRepository: MeetingLibraryRepositoryProtocol {
    private(set) var snapshot: MeetingLibrarySnapshot
    private(set) var lastError: LibraryOperationError?
    private let now: () -> Date
    private let save: ((MeetingLibrarySnapshot) throws -> Void)?
    private let saveChats: (([MeetingConversation]) throws -> Void)?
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

    init(snapshot: MeetingLibrarySnapshot? = nil, now: @escaping () -> Date = Date.init, save: ((MeetingLibrarySnapshot) throws -> Void)? = nil, saveConversations: (([MeetingConversation]) throws -> Void)? = nil) {
        self.snapshot = snapshot ?? .empty
        self.now = now
        self.save = save
        self.saveChats = saveConversations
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

    func saveConversations(_ conversations: [MeetingConversation]) -> Bool {
        guard let saveChats else {
            return transaction(failure: false) { snapshot.conversations = conversations.isEmpty ? nil : conversations; return true }
        }
        lastError = nil
        do {
            try saveChats(conversations)
            snapshot.conversations = conversations.isEmpty ? nil : conversations
            return true
        } catch { return fail(.storageFailure(error.localizedDescription)) }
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
    private func applyInsertMeeting(_ meeting: Meeting) {
        lastError = nil
        guard !snapshot.meetings.contains(where: { $0.id == meeting.id }),
              !snapshot.recentlyDeleted.contains(where: { $0.id == meeting.id }) else { _ = fail(.duplicateMeeting); return }
        snapshot.meetings.insert(meeting, at: 0)
    }
    private func applyRenameMeeting(id: UUID, title: String) -> Bool {
        lastError = nil
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return fail(.blankMeetingTitle) }
        guard let index = snapshot.meetings.firstIndex(where: { $0.id == id }) else { return fail(.meetingNotFound) }
        snapshot.meetings[index].title = title
        if snapshot.meetings[index].ai != nil {
            snapshot.meetings[index].ai?.editedSections.insert("title")
        }
        return true
    }
    private func applyTogglePin(id: UUID) -> Bool {
        lastError = nil
        guard let index = snapshot.meetings.firstIndex(where: { $0.id == id }) else { return fail(.meetingNotFound) }
        snapshot.meetings[index].isPinned.toggle()
        return true
    }
    private func applyDeleteMeeting(id: UUID) -> Meeting? {
        lastError = nil
        guard let index = snapshot.meetings.firstIndex(where: { $0.id == id }) else { _ = fail(.meetingNotFound); return nil }
        let meeting = snapshot.meetings.remove(at: index)
        snapshot.deletionMetadata[id] = MeetingDeletionMetadata(deletedAt: now(), originalFolderID: folderID(for: id))
        snapshot.recentlyDeleted.insert(meeting, at: 0)
        assign(id, to: nil)
        recordUndo(.deletedMeeting(id), message: "Meeting deleted")
        return meeting
    }
    private func applyAddAttachment(_ attachment: MeetingAttachment, to meetingID: UUID) -> Bool {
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
    private func applyCreateFolder(name: String, detail: String, accent: FolderAccent) -> MeetingFolder? {
        lastError = nil
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard validFolderName(name) else { return nil }
        let detail = detail.trimmingCharacters(in: .whitespacesAndNewlines)
        let folder = MeetingFolder(name: name, detail: detail.isEmpty ? "NEW FOLDER" : detail, accent: accent)
        snapshot.folders.insert(folder, at: 0)
        snapshot.folderContents[folder.id] = []
        return folder
    }
    private func applyRenameFolder(id: UUID, name: String) -> Bool {
        lastError = nil
        guard let index = snapshot.folders.firstIndex(where: { $0.id == id }) else { return fail(.folderNotFound) }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard validFolderName(name, excluding: id) else { return false }
        snapshot.folders[index].name = name
        return true
    }
    private func applyDeleteFolder(id: UUID) -> Bool {
        lastError = nil
        guard let index = snapshot.folders.firstIndex(where: { $0.id == id }) else { return fail(.folderNotFound) }
        let folder = snapshot.folders.remove(at: index)
        let members = snapshot.folderContents.removeValue(forKey: id) ?? []
        recordUndo(.deletedFolder(folder, index, members), message: "Folder deleted; meetings kept")
        return true
    }
    private func applyMoveMeeting(id: UUID, to folderID: UUID) -> Bool {
        lastError = nil
        guard snapshot.meetings.contains(where: { $0.id == id }) else { return fail(.meetingNotFound) }
        guard snapshot.folders.contains(where: { $0.id == folderID }) else { return fail(.folderNotFound) }
        let previous = self.folderID(for: id)
        guard previous != folderID else { return true }
        assign(id, to: folderID)
        recordUndo(.membership(meetingID: id, previous: previous, expected: folderID), message: "Meeting moved")
        return true
    }
    private func applyRemoveMeeting(id: UUID, from folderID: UUID) -> Bool {
        lastError = nil
        guard snapshot.folderContents[folderID]?.contains(id) == true else { return fail(.membershipNotFound) }
        assign(id, to: nil)
        recordUndo(.membership(meetingID: id, previous: folderID, expected: nil), message: "Meeting removed from folder")
        return true
    }
    private func applyRestoreMeeting(id: UUID) -> Bool {
        applyPurgeExpiredMeetings()
        lastError = nil
        guard let index = snapshot.recentlyDeleted.firstIndex(where: { $0.id == id }) else { return fail(.meetingNotFound) }
        let meeting = snapshot.recentlyDeleted.remove(at: index)
        let metadata = snapshot.deletionMetadata.removeValue(forKey: id)
        snapshot.meetings.insert(meeting, at: 0)
        assign(id, to: metadata?.originalFolderID)
        if case let .deletedMeeting(deletedID)? = pendingUndo?.change, deletedID == id { pendingUndo = nil }
        return true
    }
    private func applyPermanentlyDeleteMeeting(id: UUID) -> Bool {
        lastError = nil
        guard snapshot.recentlyDeleted.contains(where: { $0.id == id }) else { return fail(.meetingNotFound) }
        snapshot.recentlyDeleted.removeAll { $0.id == id }
        snapshot.deletionMetadata[id] = nil
        if case let .deletedMeeting(deletedID)? = pendingUndo?.change, deletedID == id { pendingUndo = nil }
        return true
    }
    private func applyPurgeExpiredMeetings() {
        let cutoff = now().addingTimeInterval(-30 * 24 * 60 * 60)
        let expired = Set(snapshot.deletionMetadata.filter { $0.value.deletedAt <= cutoff }.map(\.key))
        snapshot.recentlyDeleted.removeAll { expired.contains($0.id) }
        for id in expired { snapshot.deletionMetadata[id] = nil }
        if let pendingUndo, pendingUndo.action.expiresAt <= now() { self.pendingUndo = nil }
    }
    private func applyUndoLastOperation() -> Bool {
        lastError = nil
        guard undoAction != nil, let change = pendingUndo?.change else { return fail(.undoUnavailable) }
        switch change {
        case let .membership(id, previous, expected):
            guard snapshot.meetings.contains(where: { $0.id == id }), folderID(for: id) == expected else { return fail(.undoConflict) }
            assign(id, to: previous)
        case let .deletedMeeting(id):
            guard applyRestoreMeeting(id: id) else { return false }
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

    private func transaction<T>(failure: T, _ mutation: () -> T) -> T {
        let oldSnapshot = snapshot
        let oldUndo = pendingUndo
        lastError = nil
        let result = mutation()
        do {
            if snapshot != oldSnapshot { try save?(snapshot) }
            return result
        } catch {
            snapshot = oldSnapshot
            pendingUndo = oldUndo
            lastError = .storageFailure(error.localizedDescription)
            return failure
        }
    }
    func insertMeeting(_ meeting: Meeting) -> Void { transaction(failure: ()) { applyInsertMeeting(meeting) } }
    @discardableResult
    func renameMeeting(id: UUID, title: String) -> Bool { transaction(failure: false) { applyRenameMeeting(id: id, title: title) } }
    @discardableResult
    func togglePin(id: UUID) -> Bool { transaction(failure: false) { applyTogglePin(id: id) } }
    @discardableResult
    func deleteMeeting(id: UUID) -> Meeting? { transaction(failure: nil) { applyDeleteMeeting(id: id) } }
    @discardableResult
    func addAttachment(_ attachment: MeetingAttachment, to meetingID: UUID) -> Bool { transaction(failure: false) { applyAddAttachment(attachment, to: meetingID) } }
    @discardableResult
    func createFolder(name: String, detail: String, accent: FolderAccent) -> MeetingFolder? { transaction(failure: nil) { applyCreateFolder(name: name, detail: detail, accent: accent) } }
    @discardableResult
    func renameFolder(id: UUID, name: String) -> Bool { transaction(failure: false) { applyRenameFolder(id: id, name: name) } }
    @discardableResult
    func deleteFolder(id: UUID) -> Bool { transaction(failure: false) { applyDeleteFolder(id: id) } }
    @discardableResult
    func moveMeeting(id: UUID, to folderID: UUID) -> Bool { transaction(failure: false) { applyMoveMeeting(id: id, to: folderID) } }
    @discardableResult
    func removeMeeting(id: UUID, from folderID: UUID) -> Bool { transaction(failure: false) { applyRemoveMeeting(id: id, from: folderID) } }
    @discardableResult
    func restoreMeeting(id: UUID) -> Bool { transaction(failure: false) { applyRestoreMeeting(id: id) } }
    @discardableResult
    func permanentlyDeleteMeeting(id: UUID) -> Bool { transaction(failure: false) { applyPermanentlyDeleteMeeting(id: id) } }
    func purgeExpiredMeetings() -> Void { transaction(failure: ()) { applyPurgeExpiredMeetings() } }
    @discardableResult
    func undoLastOperation() -> Bool { transaction(failure: false) { applyUndoLastOperation() } }

    func commitAI(_ meeting: Meeting, expected: Meeting) -> Bool {
        transaction(failure: false) {
            guard let index = snapshot.meetings.firstIndex(where: { $0.id == meeting.id }), snapshot.meetings[index] == expected else { return fail(.undoConflict) }
            snapshot.meetings[index] = meeting
            return true
        }
    }

    func updateSection(id: UUID, edit: MeetingSectionEdit) -> Bool {
        transaction(failure: false) {
            guard let index = snapshot.meetings.firstIndex(where: { $0.id == id }) else {
                return fail(.meetingNotFound)
            }
            var ai = snapshot.meetings[index].ai ?? MeetingAI(state: snapshot.meetings[index].audioFileNames.isEmpty ? .complete : .cancelled)
            switch edit {
            case .summary(let text): snapshot.meetings[index].summary = text; ai.editedSections.insert("summary")
            case .actions(let items): snapshot.meetings[index].actionItems = items; ai.editedSections.insert("actions")
            case .transcript(let segments): snapshot.meetings[index].transcript = segments; ai.editedSections.insert("transcript"); ai.chunks = []; ai.pendingResult = nil
            case .decisions(let decisions): ai.decisions = decisions; ai.editedSections.insert("decisions")
            }
            snapshot.meetings[index].ai = ai
            return true
        }
    }

    func updateNotes(id: UUID, notes: String) -> Bool {
        transaction(failure: false) {
            guard let index = snapshot.meetings.firstIndex(where: { $0.id == id }) else { return fail(.meetingNotFound) }
            snapshot.meetings[index].personalNotes = notes
            return true
        }
    }
    func toggleActionItem(meetingID: UUID, itemID: UUID) -> Bool {
        transaction(failure: false) {
            guard let index = snapshot.meetings.firstIndex(where: { $0.id == meetingID }),
                  let itemIndex = snapshot.meetings[index].actionItems.firstIndex(where: { $0.id == itemID }) else { return fail(.meetingNotFound) }
            snapshot.meetings[index].actionItems[itemIndex].isComplete.toggle()
            var ai = snapshot.meetings[index].ai ?? MeetingAI(state: snapshot.meetings[index].audioFileNames.isEmpty ? .complete : .cancelled)
            ai.editedSections.insert("actions")
            snapshot.meetings[index].ai = ai
            return true
        }
    }
    func removeAttachment(id: UUID, from meetingID: UUID) -> Bool {
        transaction(failure: false) {
            guard let index = snapshot.meetings.firstIndex(where: { $0.id == meetingID }) else { return fail(.meetingNotFound) }
            snapshot.meetings[index].attachments.removeAll { $0.id == id }
            return true
        }
    }
    func replaceLibrary(_ replacement: MeetingLibrarySnapshot) -> Bool {
        transaction(failure: false) {
            snapshot = replacement
            pendingUndo = nil
            return true
        }
    }
}
