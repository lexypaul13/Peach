import Foundation
import Speech

nonisolated enum AISetupPhase: Equatable, Sendable {
    case checking, idle, waiting, downloading, verifying, pausing, paused, failed, unavailable, ready
}

nonisolated enum ModelInstallationEvent: Sendable {
    case waiting, downloading(Double), verifying
}

@MainActor protocol AIInstallationServing {
    func unavailableReason() async -> String?
    func speechInstalled() async -> Bool
    func installSpeech(progress: @escaping (Progress?) -> Void) async throws
    func validate(_ manifest: AIModelManifest, directory: URL) async throws -> Bool
    func install(_ manifest: AIModelManifest, root: URL, cellular: Bool,
                 event: @escaping @Sendable (ModelInstallationEvent) -> Void) async throws
}

@MainActor struct LocalAIInstallationService: AIInstallationServing {
    func unavailableReason() async -> String? {
        guard SpeechTranscriber.isAvailable else {
            return "This device doesn’t support Apple’s on-device speech transcription. Peach’s AI setup requires a compatible device."
        }
        guard await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en-US")) != nil else {
            return "English on-device transcription isn’t supported on this device. AI setup cannot finish here."
        }
        return nil
    }
    func speechInstalled() async -> Bool {
        guard SpeechTranscriber.isAvailable else { return false }
        return await SpeechTranscriber.installedLocales.contains { ["en_US", "en-US"].contains($0.identifier) }
    }
    func installSpeech(progress: @escaping (Progress?) -> Void) async throws {
        let transcriber = SpeechTranscriber(locale: Locale(identifier: "en-US"), preset: .transcriptionWithAlternatives)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            progress(request.progress)
            defer { progress(nil) }
            try await request.downloadAndInstall()
        }
        try Task.checkCancellation()
        guard await speechInstalled() else { throw AIError.message("English speech isn’t installed yet. Check your connection and retry setup.") }
    }
    func validate(_ manifest: AIModelManifest, directory: URL) async throws -> Bool {
        try await ModelDisk.validate(manifest, at: directory)
    }
    func install(_ manifest: AIModelManifest, root: URL, cellular: Bool,
                 event: @escaping @Sendable (ModelInstallationEvent) -> Void) async throws {
        try await ModelDisk.install(manifest, root: root, cellular: cellular, event: event)
    }
}
