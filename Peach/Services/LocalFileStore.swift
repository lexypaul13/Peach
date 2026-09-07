import Foundation

nonisolated enum LocalStorageError: Error, LocalizedError {
    case invalidFile, missingFile(String), invalidBackup, newerBackup, microphoneDenied, recordingFailed
    var errorDescription: String? {
        switch self {
        case .invalidFile: "This file cannot be imported."
        case .missingFile(let name): "The saved file “\(name)” is missing."
        case .invalidBackup: "This is not a valid Peach backup. Your library has not been replaced."
        case .newerBackup: "This backup needs a newer version of Peach."
        case .microphoneDenied: "Microphone access is disabled. Allow Peach to use the microphone in Settings."
        case .recordingFailed: "Recording could not start. Check microphone access and available storage, then try again."
        }
    }
}

nonisolated struct LocalFileStore: Sendable {
    let root: URL
    var media: URL { root.appendingPathComponent("Media", isDirectory: true) }
    init(root: URL) throws {
        self.root = root
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
    }
    static func live() throws -> LocalFileStore {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return try LocalFileStore(root: support.appendingPathComponent("Peach", isDirectory: true))
    }
    func url(for name: String) throws -> URL {
        guard !name.isEmpty, name == (name as NSString).lastPathComponent,
              name != ".", name != "..", !name.contains("\\") else { throw LocalStorageError.invalidFile }
        let url = media.appendingPathComponent(name)
        if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true { throw LocalStorageError.invalidFile }
        return url
    }
    func existingURL(for name: String) throws -> URL {
        let url = try url(for: name)
        guard FileManager.default.fileExists(atPath: url.path) else { throw LocalStorageError.missingFile(name) }
        return url
    }
    func importFile(_ source: URL) throws -> String {
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }
        let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw LocalStorageError.invalidFile }
        let ext = source.pathExtension.lowercased().filter { $0.isLetter || $0.isNumber }
        let name = UUID().uuidString + (ext.isEmpty ? "" : "." + ext)
        let destination = try url(for: name)
        do {
            try FileManager.default.copyItem(at: source, to: destination)
            try FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: destination.path)
            return name
        } catch { try? FileManager.default.removeItem(at: destination); throw error }
    }
    func remove(_ names: Set<String>) throws {
        for name in names {
            let url = try url(for: name)
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        }
    }
    func storageBytes() throws -> Int64 {
        try FileManager.default.contentsOfDirectory(at: media, includingPropertiesForKeys: [.fileSizeKey])
            .reduce(0) { total, url in total + Int64(try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
    }
    func cleanupOrphans(keeping names: Set<String>, olderThan cutoff: Date) throws {
        for url in try FileManager.default.contentsOfDirectory(at: media, includingPropertiesForKeys: [.contentModificationDateKey]) {
            if !names.contains(url.lastPathComponent),
               let date = try url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, date < cutoff {
                try remove([url.lastPathComponent])
            }
        }
    }
}

extension MeetingLibrarySnapshot {
    nonisolated var referencedFileNames: Set<String> {
        Set((meetings + recentlyDeleted).flatMap { $0.audioFileNames + $0.attachments.compactMap(\.fileName) })
    }
}
extension RecordingDraft {
    nonisolated var referencedFileNames: Set<String> { Set(audioFileNames + attachments.compactMap(\.fileName)) }
}

nonisolated struct LibraryBackupManifest: Codable {
    var version = 3
    var snapshot: MeetingLibrarySnapshot
}

/// Copies media before database replacement. Original files remain recoverable if a save fails.
nonisolated struct LocalBackupService {
    let files: LocalFileStore
    func export(_ snapshot: MeetingLibrarySnapshot) throws -> URL {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let package = parent.appendingPathComponent("Peach.peachbackup", isDirectory: true)
        let media = package.appendingPathComponent("Media", isDirectory: true)
        try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
        do {
            for name in snapshot.referencedFileNames {
                try FileManager.default.copyItem(at: files.existingURL(for: name), to: media.appendingPathComponent(name))
            }
            try JSONEncoder().encode(LibraryBackupManifest(snapshot: snapshot)).write(to: package.appendingPathComponent("manifest.json"), options: .atomic)
            return package
        } catch { try? FileManager.default.removeItem(at: parent); throw error }
    }
    func prepareImport(_ source: URL) throws -> (snapshot: MeetingLibrarySnapshot, importedNames: Set<String>) {
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }
        let mediaURL = source.appendingPathComponent("Media", isDirectory: true)
        let manifestURL = source.appendingPathComponent("manifest.json")
        for url in [source, mediaURL, manifestURL] {
            guard try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else { throw LocalStorageError.invalidBackup }
        }
        let manifest = try JSONDecoder().decode(LibraryBackupManifest.self, from: Data(contentsOf: source.appendingPathComponent("manifest.json")))
        guard (1...3).contains(manifest.version) else { throw LocalStorageError.newerBackup }
        var snapshot = manifest.snapshot
        let chats = snapshot.conversations ?? []
        guard Set(chats.map(\.id)).count == chats.count,
              chats.allSatisfy({ Set($0.messages.map(\.id)).count == $0.messages.count }) else { throw LocalStorageError.invalidBackup }
        let meetings = snapshot.meetings + snapshot.recentlyDeleted
        let ids = Set(meetings.map(\.id)); let folderIDs = Set(snapshot.folders.map(\.id))
        guard ids.count == meetings.count, folderIDs.count == snapshot.folders.count,
              Set(snapshot.deletionMetadata.keys) == Set(snapshot.recentlyDeleted.map(\.id)) else { throw LocalStorageError.invalidBackup }
        let names = snapshot.folders.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        guard names.allSatisfy({ !$0.isEmpty }), Set(names).count == names.count,
              meetings.allSatisfy({ ($0.durationSeconds ?? 0) >= 0 }) else { throw LocalStorageError.invalidBackup }
        var assigned = Set<UUID>()
        for (folderID, members) in snapshot.folderContents {
            guard folderIDs.contains(folderID), members.isSubset(of: Set(snapshot.meetings.map(\.id))), assigned.isDisjoint(with: members) else { throw LocalStorageError.invalidBackup }
            assigned.formUnion(members)
        }
        var mapping: [String: String] = [:]
        do {
            for name in snapshot.referencedFileNames {
                _ = try files.url(for: name)
                let sourceFile = source.appendingPathComponent("Media", isDirectory: true).appendingPathComponent(name)
                mapping[name] = try files.importFile(sourceFile)
            }
            func remap(_ meeting: Meeting) -> Meeting {
                var meeting = meeting
                meeting.audioFileNames = meeting.audioFileNames.compactMap { mapping[$0] }
                meeting.attachments = meeting.attachments.map { attachment in
                    var attachment = attachment
                    attachment.fileName = attachment.fileName.flatMap { mapping[$0] }
                    return attachment
                }
                return meeting
            }
            snapshot.meetings = snapshot.meetings.map(remap)
            snapshot.recentlyDeleted = snapshot.recentlyDeleted.map(remap)
            return (snapshot, Set(mapping.values))
        } catch { try? files.remove(Set(mapping.values)); throw error }
    }
}

nonisolated struct BackupBusyError: Error, LocalizedError {
    var errorDescription: String? { "Finish or discard the current recording before backing up or restoring the library." }
}
nonisolated enum LocalFileOperations {
    @concurrent static func importFile(_ url: URL, files: LocalFileStore) async throws -> String { try files.importFile(url) }
    @concurrent static func exportBackup(_ snapshot: MeetingLibrarySnapshot, files: LocalFileStore) async throws -> URL {
        try LocalBackupService(files: files).export(snapshot)
    }
    @concurrent static func prepareBackup(_ url: URL, files: LocalFileStore) async throws -> (snapshot: MeetingLibrarySnapshot, importedNames: Set<String>) {
        try LocalBackupService(files: files).prepareImport(url)
    }
}

extension LocalFileOperations {
    @concurrent static func storageBytes(files: LocalFileStore) async throws -> Int64 { try files.storageBytes() }
}

extension LocalFileOperations {
    @concurrent static func cleanup(files: LocalFileStore, keeping: Set<String>, cutoff: Date) async throws {
        try files.cleanupOrphans(keeping: keeping, olderThan: cutoff)
    }
}
