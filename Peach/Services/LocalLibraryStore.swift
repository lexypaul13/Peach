import Foundation
import SwiftData

nonisolated enum PeachSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { .init(1, 0, 0) }
    static var models: [any PersistentModel.Type] { [Folder.self, SavedMeeting.self, Draft.self] }

    @Model nonisolated final class Folder {
        @Attribute(.unique) var id: UUID
        var name: String
        var detail: String
        var position: Int
        @Relationship(deleteRule: .nullify, inverse: \SavedMeeting.folder) var meetings: [SavedMeeting] = []
        init(id: UUID, name: String, detail: String, position: Int) {
            self.id = id; self.name = name; self.detail = detail; self.position = position
        }
    }
    @Model nonisolated final class SavedMeeting {
        @Attribute(.unique) var id: UUID
        var title: String
        var notes: String
        var summary: String
        var recordedAt: Date?
        var durationSeconds: Double?
        var legacyDate: String
        var legacyDuration: String
        var isPinned: Bool
        var position: Int
        var deletedAt: Date?
        var originalFolderID: UUID?
        var folder: Folder?
        var attachments: Data
        var transcript: Data
        var actionItems: Data
        var audioFileNames: [String]
        init(meeting: Meeting, position: Int) throws {
            id = meeting.id; title = meeting.title; notes = meeting.personalNotes; summary = meeting.summary
            recordedAt = meeting.recordedAt; durationSeconds = meeting.durationSeconds
            legacyDate = meeting.date; legacyDuration = meeting.duration; isPinned = meeting.isPinned
            self.position = position
            attachments = try JSONEncoder().encode(meeting.attachments)
            transcript = try JSONEncoder().encode(meeting.transcript)
            actionItems = try JSONEncoder().encode(meeting.actionItems)
            audioFileNames = meeting.audioFileNames
        }
    }
    @Model nonisolated final class Draft {
        @Attribute(.unique) var id: UUID
        var payload: Data
        init(id: UUID, payload: Data) { self.id = id; self.payload = payload }
    }
}

nonisolated enum PeachSchemaV2: VersionedSchema {
    static var versionIdentifier: Schema.Version { .init(2, 0, 0) }
    static var models: [any PersistentModel.Type] { [Folder.self, SavedMeeting.self, Draft.self] }

    @Model nonisolated final class Folder {
        @Attribute(.unique) var id: UUID
        var name: String
        var detail: String
        var position: Int
        @Relationship(deleteRule: .nullify, inverse: \SavedMeeting.folder) var meetings: [SavedMeeting] = []
        init(id: UUID, name: String, detail: String, position: Int) {
            self.id = id; self.name = name; self.detail = detail; self.position = position
        }
    }
    @Model nonisolated final class SavedMeeting {
        @Attribute(.unique) var id: UUID
        var ai: Data?
        var title: String
        var notes: String
        var summary: String
        var recordedAt: Date?
        var durationSeconds: Double?
        var legacyDate: String
        var legacyDuration: String
        var isPinned: Bool
        var position: Int
        var deletedAt: Date?
        var originalFolderID: UUID?
        var folder: Folder?
        var attachments: Data
        var transcript: Data
        var actionItems: Data
        var audioFileNames: [String]
        init(meeting: Meeting, position: Int) throws {
            id = meeting.id; title = meeting.title; notes = meeting.personalNotes; summary = meeting.summary
            recordedAt = meeting.recordedAt; durationSeconds = meeting.durationSeconds
            legacyDate = meeting.date; legacyDuration = meeting.duration; isPinned = meeting.isPinned
            self.position = position
            attachments = try JSONEncoder().encode(meeting.attachments)
            transcript = try JSONEncoder().encode(meeting.transcript)
            actionItems = try JSONEncoder().encode(meeting.actionItems)
            audioFileNames = meeting.audioFileNames
        }
    }
    @Model nonisolated final class Draft {
        @Attribute(.unique) var id: UUID
        var payload: Data
        init(id: UUID, payload: Data) { self.id = id; self.payload = payload }
    }
}

nonisolated enum PeachSchemaV3: VersionedSchema {
    static var versionIdentifier: Schema.Version { .init(3, 0, 0) }
    static var models: [any PersistentModel.Type] { [Folder.self, SavedMeeting.self, Draft.self, Conversation.self] }

    @Model nonisolated final class Folder {
        @Attribute(.unique) var id: UUID
        var name: String
        var detail: String
        var position: Int
        @Relationship(deleteRule: .nullify, inverse: \SavedMeeting.folder) var meetings: [SavedMeeting] = []
        init(id: UUID, name: String, detail: String, position: Int) {
            self.id = id; self.name = name; self.detail = detail; self.position = position
        }
    }
    @Model nonisolated final class SavedMeeting {
        @Attribute(.unique) var id: UUID
        var ai: Data?
        var title: String
        var notes: String
        var summary: String
        var recordedAt: Date?
        var durationSeconds: Double?
        var legacyDate: String
        var legacyDuration: String
        var isPinned: Bool
        var position: Int
        var deletedAt: Date?
        var originalFolderID: UUID?
        var folder: Folder?
        var attachments: Data
        var transcript: Data
        var actionItems: Data
        var audioFileNames: [String]
        init(meeting: Meeting, position: Int) throws {
            id = meeting.id; title = meeting.title; notes = meeting.personalNotes; summary = meeting.summary
            recordedAt = meeting.recordedAt; durationSeconds = meeting.durationSeconds
            legacyDate = meeting.date; legacyDuration = meeting.duration; isPinned = meeting.isPinned
            self.position = position
            attachments = try JSONEncoder().encode(meeting.attachments)
            transcript = try JSONEncoder().encode(meeting.transcript)
            actionItems = try JSONEncoder().encode(meeting.actionItems)
            audioFileNames = meeting.audioFileNames
        }
    }
    @Model nonisolated final class Draft {
        @Attribute(.unique) var id: UUID
        var payload: Data
        init(id: UUID, payload: Data) { self.id = id; self.payload = payload }
    }
    @Model nonisolated final class Conversation {
        @Attribute(.unique) var id: UUID
        var payload: Data
        init(id: UUID, payload: Data) { self.id = id; self.payload = payload }
    }

}

nonisolated enum PeachMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [PeachSchemaV1.self, PeachSchemaV2.self, PeachSchemaV3.self] }
    static var stages: [MigrationStage] { [.lightweight(fromVersion: PeachSchemaV1.self, toVersion: PeachSchemaV2.self), .lightweight(fromVersion: PeachSchemaV2.self, toVersion: PeachSchemaV3.self)] }
}

/// Owns all SwiftData access on the main actor; views receive value snapshots only.
@MainActor final class LocalLibraryStore {
    let container: ModelContainer
    private let context: ModelContext
    init(url: URL) throws {
        let schema = Schema(versionedSchema: PeachSchemaV3.self)
        let configuration = ModelConfiguration("Peach", schema: schema, url: url, cloudKitDatabase: .none)
        container = try ModelContainer(for: schema, migrationPlan: PeachMigrationPlan.self, configurations: [configuration])
        context = ModelContext(container)
        context.autosaveEnabled = false
    }

    func load() throws -> MeetingLibrarySnapshot {
        let folders = try context.fetch(FetchDescriptor<PeachSchemaV3.Folder>(sortBy: [SortDescriptor(\.position)]))
        let records = try context.fetch(FetchDescriptor<PeachSchemaV3.SavedMeeting>(sortBy: [SortDescriptor(\.position)]))
        var snapshot = MeetingLibrarySnapshot.empty
        snapshot.folders = folders.map { MeetingFolder(id: $0.id, name: $0.name, detail: $0.detail, accent: .beige) }
        snapshot.folderContents = Dictionary(uniqueKeysWithValues: folders.map { ($0.id, Set<UUID>()) })
        let decoder = JSONDecoder()
        for row in records {
            var meeting = Meeting(id: row.id, title: row.title, date: row.legacyDate, duration: row.legacyDuration,
                                  summary: row.summary, personalNotes: row.notes, isPinned: row.isPinned,
                                  attachments: try decoder.decode([MeetingAttachment].self, from: row.attachments),
                                  transcript: try decoder.decode([TranscriptSegment].self, from: row.transcript),
                                  actionItems: try decoder.decode([MeetingActionItem].self, from: row.actionItems))
            meeting.ai = try row.ai.map { try decoder.decode(MeetingAI.self, from: $0) }
            meeting.recordedAt = row.recordedAt; meeting.durationSeconds = row.durationSeconds
            meeting.audioFileNames = row.audioFileNames
            if let deletedAt = row.deletedAt {
                snapshot.recentlyDeleted.append(meeting)
                snapshot.deletionMetadata[row.id] = .init(deletedAt: deletedAt, originalFolderID: row.originalFolderID)
            } else {
                snapshot.meetings.append(meeting)
                if let folder = row.folder { snapshot.folderContents[folder.id, default: []].insert(row.id) }
            }
        }
        let conversations = try context.fetch(FetchDescriptor<PeachSchemaV3.Conversation>())
            .map { try decoder.decode(MeetingConversation.self, from: $0.payload) }
            .sorted { $0.updatedAt > $1.updatedAt }
        snapshot.conversations = conversations.isEmpty ? nil : conversations
        return snapshot
    }

    func save(_ snapshot: MeetingLibrarySnapshot) throws {
        do {
            let oldFolders = try context.fetch(FetchDescriptor<PeachSchemaV3.Folder>())
            var folders = Dictionary(uniqueKeysWithValues: oldFolders.map { ($0.id, $0) })
            for (position, folder) in snapshot.folders.enumerated() {
                let row: PeachSchemaV3.Folder
                if let existing = folders[folder.id] { row = existing }
                else {
                    row = .init(id: folder.id, name: folder.name, detail: folder.detail, position: position)
                    context.insert(row); folders[folder.id] = row
                }
                row.name = folder.name; row.detail = folder.detail; row.position = position
            }
            let oldMeetings = try context.fetch(FetchDescriptor<PeachSchemaV3.SavedMeeting>())
            let records = Dictionary(uniqueKeysWithValues: oldMeetings.map { ($0.id, $0) })
            let allMeetings = snapshot.meetings + snapshot.recentlyDeleted
            let activeIDs = Set(allMeetings.map(\.id))
            let encoder = JSONEncoder()
            for (position, meeting) in allMeetings.enumerated() {
                let row: PeachSchemaV3.SavedMeeting
                if let existing = records[meeting.id] { row = existing }
                else { row = try .init(meeting: meeting, position: position); context.insert(row) }
                row.ai = try meeting.ai.map { try encoder.encode($0) }
                row.title = meeting.title; row.notes = meeting.personalNotes; row.summary = meeting.summary
                row.recordedAt = meeting.recordedAt; row.durationSeconds = meeting.durationSeconds
                row.legacyDate = meeting.date; row.legacyDuration = meeting.duration
                row.isPinned = meeting.isPinned; row.position = position
                row.attachments = try encoder.encode(meeting.attachments)
                row.transcript = try encoder.encode(meeting.transcript)
                row.actionItems = try encoder.encode(meeting.actionItems)
                row.audioFileNames = meeting.audioFileNames
                row.deletedAt = snapshot.deletionMetadata[meeting.id]?.deletedAt
                row.originalFolderID = snapshot.deletionMetadata[meeting.id]?.originalFolderID
                row.folder = snapshot.folders.first { snapshot.folderContents[$0.id]?.contains(meeting.id) == true }.flatMap { folders[$0.id] }
            }
            for row in oldMeetings where !activeIDs.contains(row.id) { context.delete(row) }
            let folderIDs = Set(snapshot.folders.map(\.id))
            for row in oldFolders where !folderIDs.contains(row.id) { context.delete(row) }
            try writeConversations(snapshot.conversations ?? [])
            try context.save()
        } catch { context.rollback(); throw error }
    }

    /// Streaming checkpoints write chat rows only, rather than re-encoding every transcript.
    func saveConversations(_ conversations: [MeetingConversation]) throws {
        do { try writeConversations(conversations); try context.save() }
        catch { context.rollback(); throw error }
    }
    private func writeConversations(_ chats: [MeetingConversation]) throws {
            let oldChats = try context.fetch(FetchDescriptor<PeachSchemaV3.Conversation>())
            let chatIDs = Set(chats.map(\.id))
            for chat in chats {
                let payload = try JSONEncoder().encode(chat)
                if let row = oldChats.first(where: { $0.id == chat.id }) {
                    if row.payload != payload { row.payload = payload }
                } else { context.insert(PeachSchemaV3.Conversation(id: chat.id, payload: payload)) }
            }
            for row in oldChats where !chatIDs.contains(row.id) { context.delete(row) }
    }

    func loadDraft() throws -> RecordingDraft? {
        let records = try context.fetch(FetchDescriptor<PeachSchemaV3.Draft>())
        guard records.count <= 1 else { throw LocalStorageError.invalidBackup }
        return try records.first.map { try JSONDecoder().decode(RecordingDraft.self, from: $0.payload) }
    }
    func saveDraft(_ draft: RecordingDraft?) throws {
        do {
            let rows = try context.fetch(FetchDescriptor<PeachSchemaV3.Draft>())
            if let draft {
                let data = try JSONEncoder().encode(draft)
                if let row = rows.first { row.id = draft.id; row.payload = data }
                else { context.insert(PeachSchemaV3.Draft(id: draft.id, payload: data)) }
            } else { rows.forEach { context.delete($0) } }
            try context.save()
        } catch { context.rollback(); throw error }
    }
}
