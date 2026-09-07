import Foundation
import CryptoKit
import Observation
import Speech

nonisolated struct AIModelManifest: Codable, Sendable, Identifiable {
    var id: String
    var repository: String
    var revision: String
    var files: [ModelFile]
    var bytes: Int64 { files.reduce(0) { $0 + $1.bytes } }
    struct ModelFile: Codable, Sendable {
        var path: String
        var bytes: Int64
        var sha256: String
    }
}
nonisolated final class ModelDownloadProgress: NSObject, URLSessionDownloadDelegate {
    let changed: @Sendable (Int64) -> Void
    init(changed: @escaping @Sendable (Int64) -> Void) { self.changed = changed }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) { changed(totalBytesWritten) }
}
nonisolated enum ModelDisk {
    static func valid(_ url: URL, file: AIModelManifest.ModelFile) throws -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isSymbolicLinkKey])
        guard values.isSymbolicLink != true, Int64(values.fileSize ?? -1) == file.bytes else { return false }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hash = SHA256()
        while let data = try handle.read(upToCount: 1024 * 1024), !data.isEmpty {
            try Task.checkCancellation()
            hash.update(data: data)
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined() == file.sha256
    }
    @concurrent static func validate(_ manifest: AIModelManifest, at directory: URL) async throws -> Bool {
        for file in manifest.files {
            guard try valid(directory.appendingPathComponent(file.path), file: file) else { return false }
        }
        return true
    }
    @concurrent static func install(_ manifest: AIModelManifest, root: URL, cellular: Bool,
                                   progress: @escaping @Sendable (Double) -> Void) async throws {
        let fm = FileManager.default
        let staging = root.appendingPathComponent("staging-" + manifest.id + "-" + manifest.revision)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        let free = try root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage ?? 0
        guard free > manifest.bytes + 256 * 1024 * 1024 else { throw AIError.message("Free more storage before installing AI models.") }
        let config = URLSessionConfiguration.default
        config.allowsCellularAccess = cellular
        config.allowsExpensiveNetworkAccess = cellular
        config.waitsForConnectivity = true
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        var completed: Int64 = 0
        for file in manifest.files {
            try Task.checkCancellation()
            guard !file.path.split(separator: "/").contains(".."), !file.path.hasPrefix("/") else { throw AIError.message("Invalid model path.") }
            let target = staging.appendingPathComponent(file.path)
            if try valid(target, file: file) { completed += file.bytes; continue }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            let baseline = completed
            let delegate = ModelDownloadProgress { count in progress(Double(baseline + count) / Double(manifest.bytes)) }
            let url = URL(string: "https://huggingface.co/\(manifest.repository)/resolve/\(manifest.revision)/\(file.path)")!
            let (temporary, response) = try await session.download(from: url, delegate: delegate)
            defer { try? fm.removeItem(at: temporary) }
            guard (response as? HTTPURLResponse)?.statusCode == 200, try valid(temporary, file: file) else {
                throw AIError.message("A model file did not pass validation. Retry the download.")
            }
            try? fm.removeItem(at: target)
            try fm.moveItem(at: temporary, to: target)
            completed += file.bytes
            progress(Double(completed) / Double(manifest.bytes))
        }
        try Task.checkCancellation()
        try JSONEncoder().encode(manifest).write(to: staging.appendingPathComponent("installation.json"), options: .atomic)
        let destination = root.appendingPathComponent(manifest.id + "-" + manifest.revision)
        if fm.fileExists(atPath: destination.path) {
            _ = try fm.replaceItemAt(destination, withItemAt: staging)
        } else { try fm.moveItem(at: staging, to: destination) }
    }
}

@MainActor @Observable final class AIModelInstaller {
    let root: URL
    let manifests: [AIModelManifest]
    private(set) var ready: Set<String> = []
    private(set) var speechProgress: Progress?
    private(set) var progress: [String: Double] = [:]
    private(set) var status = "Checking offline AI"
    private(set) var error: String?
    private(set) var busy = false
    var allowCellular = false
    var onReady: (() -> Void)?
    @ObservationIgnored private var task: Task<Void, Never>?
    var allReady: Bool { ready.isSuperset(of: ["speech", "speakers", "qwen"]) }
    var qwenRevision: String { manifests.first { $0.id == "qwen" }!.revision }
    init(root: URL, manifests suppliedManifests: [AIModelManifest]? = nil, ready initialReady: Set<String> = []) throws {
        self.root = root.appendingPathComponent("AIModels")
        try FileManager.default.createDirectory(at: self.root, withIntermediateDirectories: true)
        var url = self.root
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try url.setResourceValues(values)
        ready = initialReady
        if let suppliedManifests { manifests = suppliedManifests; return }
        guard let manifestURL = Bundle.main.url(forResource: "ModelManifest", withExtension: "json") else { throw AIError.message("The AI installation manifest is missing.") }
        manifests = try JSONDecoder().decode([AIModelManifest].self, from: Data(contentsOf: manifestURL))
    }
    func directory(_ id: String) throws -> URL {
        guard ready.contains(id), let manifest = manifests.first(where: { $0.id == id }) else { throw AIError.message("Prepare offline AI in Settings first.") }
        return root.appendingPathComponent(id + "-" + manifest.revision)
    }
    func check() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        ready = []
        do {
            for manifest in manifests {
                if try await ModelDisk.validate(manifest, at: root.appendingPathComponent(manifest.id + "-" + manifest.revision)) { ready.insert(manifest.id) }
            }
            if SpeechTranscriber.isAvailable, await SpeechTranscriber.installedLocales.contains(where: { $0.identifier == "en_US" || $0.identifier == "en-US" }) { ready.insert("speech") }
            // A status line describes state; "Prepare offline AI" is the button's job.
            status = allReady ? "Offline AI ready" : "Offline AI is not set up yet"
        } catch { self.error = error.localizedDescription }
        onReady?()
    }
    func install() {
        guard !busy else { return }
        busy = true; error = nil
        task = Task {
            defer { busy = false; task = nil; onReady?() }
            do {
                guard SpeechTranscriber.isAvailable else { throw AIError.message("Apple speech transcription is unavailable on this device.") }
                let locale = Locale(identifier: "en-US")
                guard await SpeechTranscriber.supportedLocale(equivalentTo: locale) != nil else { throw AIError.message("English transcription is unavailable on this device.") }
                status = "Preparing English speech"
                let transcriber = SpeechTranscriber(locale: locale, preset: .transcriptionWithAlternatives)
                if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                    speechProgress = request.progress
                    try await request.downloadAndInstall()
                    speechProgress = nil
                }
                ready.insert("speech")
                for manifest in manifests where !ready.contains(manifest.id) {
                    status = "Downloading \(manifest.id == "qwen" ? "meeting AI" : "speaker models")"
                    try await ModelDisk.install(manifest, root: root, cellular: allowCellular) { [weak owner = self] fraction in
                        Task { @MainActor [weak owner] in owner?.progress[manifest.id] = fraction }
                    }
                    ready.insert(manifest.id)
                }
                status = "Offline AI ready"
            } catch is CancellationError { status = "Setup paused. Tap Prepare to retry." }
            catch { self.error = error.localizedDescription; status = "Setup needs attention" }
        }
    }
    func cancel() { task?.cancel() }
}
