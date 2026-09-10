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
    let waiting: @Sendable () -> Void
    init(changed: @escaping @Sendable (Int64) -> Void, waiting: @escaping @Sendable () -> Void) {
        self.changed = changed; self.waiting = waiting
    }
    func urlSession(_ session: URLSession, taskIsWaitingForConnectivity task: URLSessionTask) { waiting() }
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
                                   event: @escaping @Sendable (ModelInstallationEvent) -> Void) async throws {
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
            event(.verifying)
            if try valid(target, file: file) { completed += file.bytes; continue }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            let baseline = completed
            event(.downloading(Double(baseline) / Double(manifest.bytes)))
            let delegate = ModelDownloadProgress(changed: { count in
                event(.downloading(Double(baseline + count) / Double(manifest.bytes)))
            }, waiting: { event(.waiting) })
            let url = URL(string: "https://huggingface.co/\(manifest.repository)/resolve/\(manifest.revision)/\(file.path)")!
            let (temporary, response) = try await session.download(from: url, delegate: delegate)
            defer { try? fm.removeItem(at: temporary) }
            event(.verifying)
            guard (response as? HTTPURLResponse)?.statusCode == 200, try valid(temporary, file: file) else {
                throw AIError.message("A model file did not pass validation. Retry the download.")
            }
            try? fm.removeItem(at: target)
            try fm.moveItem(at: temporary, to: target)
            completed += file.bytes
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
    private(set) var phase: AISetupPhase = .checking
    private(set) var component: String?
    private(set) var error: String?
    private(set) var unavailableReason: String?
    private(set) var busy = false
    private(set) var hasChecked = false
    private(set) var downloadStartedAt: Date?
    private(set) var downloadFinishedAt: Date?
    private(set) var downloadEstimate = DownloadTimeEstimate()
    var allowCellular = false
    var onReady: (() -> Void)?
    @ObservationIgnored private let service: any AIInstallationServing
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var operation = UUID()
    var allReady: Bool { ready.isSuperset(of: ["speech", "speakers", "qwen"]) }
    var canContinue: Bool { allReady && phase == .ready && !busy }
    var canInstall: Bool { !busy && hasChecked && unavailableReason == nil && !allReady }
    var totalBytes: Int64 { manifests.reduce(0) { $0 + $1.bytes } }
    var qwenRevision: String { manifests.first { $0.id == "qwen" }!.revision }
    static func title(_ id: String) -> String {
        switch id { case "speech": "English speech"; case "speakers": "Speaker detection"; default: "Meeting AI" }
    }
    var status: String {
        let name = component.map(Self.title) ?? "offline AI"
        switch phase {
        case .checking: return "Checking offline AI"
        case .idle: return "Ready to download"
        case .waiting: return allowCellular ? "Waiting for an internet connection" : "Waiting for Wi-Fi"
        case .downloading: return "Downloading \(name)"
        case .verifying: return "Verifying \(name)"
        case .pausing: return "Pausing setup…"
        case .paused: return "Setup paused"
        case .failed: return "Setup needs attention"
        case .unavailable: return "This device isn’t supported"
        case .ready: return "Offline AI ready"
        }
    }
    init(root: URL, manifests suppliedManifests: [AIModelManifest]? = nil, ready initialReady: Set<String> = [],
         service: (any AIInstallationServing)? = nil) throws {
        self.root = root.appendingPathComponent("AIModels")
        self.service = service ?? LocalAIInstallationService()
        try FileManager.default.createDirectory(at: self.root, withIntermediateDirectories: true)
        var url = self.root
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try url.setResourceValues(values)
        ready = initialReady
        if let suppliedManifests { manifests = suppliedManifests }
        else {
            guard let manifestURL = Bundle.main.url(forResource: "ModelManifest", withExtension: "json") else {
                throw AIError.message("The AI installation manifest is missing.")
            }
            manifests = try JSONDecoder().decode([AIModelManifest].self, from: Data(contentsOf: manifestURL))
        }
    }
    private func location(_ manifest: AIModelManifest) -> URL {
        root.appendingPathComponent(manifest.id + "-" + manifest.revision)
    }
    func directory(_ id: String) throws -> URL {
        guard ready.contains(id), let manifest = manifests.first(where: { $0.id == id }) else {
            throw AIError.message("Finish AI setup to continue.")
        }
        return location(manifest)
    }
    func checkIfNeeded() async { if !hasChecked { await check() } }
    func check() async {
        guard !busy else { return }
        busy = true; phase = .checking; error = nil; ready = []
        defer { busy = false; onReady?() }
        do {
            var verified = Set<String>()
            unavailableReason = await service.unavailableReason()
            for manifest in manifests {
                if try await service.validate(manifest, directory: location(manifest)) { verified.insert(manifest.id) }
            }
            if await service.speechInstalled() { verified.insert("speech") }
            try Task.checkCancellation()
            ready = verified
            hasChecked = true
            phase = unavailableReason != nil ? .unavailable : allReady ? .ready : .idle
        } catch is CancellationError { phase = .paused }
        catch { self.error = error.localizedDescription; phase = .failed; hasChecked = true }
    }
    func install() {
        guard canInstall else { return }
        busy = true; error = nil; progress = [:]
        downloadStartedAt = .now; downloadFinishedAt = nil; downloadEstimate.reset()
        operation = UUID()
        let current = operation
        task = Task {
            defer {
                downloadFinishedAt = .now; downloadEstimate.reset()
                busy = false; task = nil; component = nil; speechProgress = nil; onReady?()
            }
            do {
                unavailableReason = await service.unavailableReason()
                try Task.checkCancellation()
                if unavailableReason != nil { phase = .unavailable; return }
                if !ready.contains("speech") {
                    component = "speech"; phase = .downloading
                    try await service.installSpeech { self.speechProgress = $0 }
                    try Task.checkCancellation()
                    guard await service.speechInstalled() else { throw AIError.message("English speech could not be verified. Retry setup.") }
                    ready.insert("speech")
                }
                for manifest in manifests where !ready.contains(manifest.id) {
                    try Task.checkCancellation()
                    component = manifest.id; phase = .downloading
                    downloadEstimate.reset()
                    try await service.install(manifest, root: root, cellular: allowCellular) { [weak owner = self] event in
                        Task { @MainActor [weak owner] in
                            guard let self = owner, self.operation == current, self.busy, self.component == manifest.id,
                                  self.phase != .pausing else { return }
                            switch event {
                            case .waiting: self.phase = .waiting; self.downloadEstimate.reset()
                            case .downloading(let fraction):
                                if self.phase != .downloading { self.downloadEstimate.reset() }
                                self.downloadEstimate.record(fraction, at: ProcessInfo.processInfo.systemUptime)
                                self.phase = .downloading; self.progress[manifest.id] = min(1, max(0, fraction))
                            case .verifying: self.phase = .verifying; self.downloadEstimate.reset()
                            }
                        }
                    }
                    try Task.checkCancellation()
                    component = nil // Late download callbacks must not replace final verification.
                    phase = .verifying
                    guard try await service.validate(manifest, directory: location(manifest)) else {
                        throw AIError.message("A model file did not pass validation. Retry setup.")
                    }
                    ready.insert(manifest.id)
                }
                try Task.checkCancellation()
                guard allReady else { throw AIError.message("Some AI components are missing. Retry setup.") }
                phase = .ready
            } catch {
                if Task.isCancelled || (error as? URLError)?.code == .cancelled {
                    phase = .paused; self.error = nil
                } else {
                    self.error = error.localizedDescription; phase = .failed
                }
            }
        }
    }
    func cancel() {
        guard task != nil else { return }
        phase = .pausing
        task?.cancel()
    }
    func pauseForBackground() { cancel() }
}
