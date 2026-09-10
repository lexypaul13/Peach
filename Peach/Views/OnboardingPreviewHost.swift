#if DEBUG
import SwiftUI

/// Isolated UI-test host. Never opens the user's library, microphone or network.
struct OnboardingPreviewHost: View {
    @State private var store: OnboardingStore
    @State private var installer: AIModelInstaller?
    @State private var model = PeachAppViewModel(dependencies: .preview())
    init() {
        let arguments = ProcessInfo.processInfo.arguments
        let suite = "Peach.OnboardingUITests"
        guard let defaults = UserDefaults(suiteName: suite) else { fatalError("Cannot create isolated test preferences") }
        if arguments.contains("--onboarding-reset") { defaults.removePersistentDomain(forName: suite) }
        _store = State(initialValue: OnboardingStore(persistence: OnboardingPreferences(defaults: defaults),
            libraryExisted: arguments.contains("--onboarding-existing")))
        let service = OnboardingPreviewInstaller(
            installed: arguments.contains("--onboarding-installed"),
            unsupported: arguments.contains("--onboarding-unsupported"),
            failOnce: arguments.contains("--onboarding-failure"),
            waiting: arguments.contains("--onboarding-waiting"))
        let manifests = ["speakers", "qwen"].map {
            AIModelManifest(id: $0, repository: "preview", revision: "preview", files: [.init(path: "model", bytes: $0 == "qwen" ? 984013244 : 21599417, sha256: "preview")])
        }
        _installer = State(initialValue: try? AIModelInstaller(root: .temporaryDirectory.appendingPathComponent("Peach-Onboarding-Preview"), manifests: manifests, service: service))
    }
    var body: some View {
        Group {
            if store.isComplete { PeachInteractiveAppFlow(viewModel: model) }
            else { PeachOnboardingView(store: store, installer: installer,
                microphoneService: OnboardingPreviewMicrophone()) }
        }
        .dynamicTypeSize(ProcessInfo.processInfo.arguments.contains("--onboarding-large-text") ? .accessibility3 : .large)
        .environment(\.onboardingStaticPreviews, ProcessInfo.processInfo.arguments.contains("--onboarding-reduce-motion"))
    }
}

@MainActor @Observable private final class OnboardingPreviewMicrophone: MicrophonePermissionServing {
    var status: MicrophoneAccess = .undetermined
    func request() async -> Bool {
        status = ProcessInfo.processInfo.arguments.contains("--onboarding-microphone-denied") ? .denied : .granted
        return status == .granted
    }
}

@MainActor private final class OnboardingPreviewInstaller: AIInstallationServing {
    private var installed: Set<String>
    private let unsupported: Bool
    private var failOnce: Bool
    private let waiting: Bool
    init(installed: Bool, unsupported: Bool, failOnce: Bool, waiting: Bool) {
        self.installed = installed ? ["speech", "speakers", "qwen"] : []
        self.unsupported = unsupported; self.failOnce = failOnce; self.waiting = waiting
    }
    func unavailableReason() async -> String? { unsupported ? "English on-device transcription isn’t supported on this device." : nil }
    func speechInstalled() async -> Bool { installed.contains("speech") }
    func installSpeech(progress: @escaping (Progress?) -> Void) async throws {
        try await Task.sleep(for: .milliseconds(400))
        installed.insert("speech")
    }
    func validate(_ manifest: AIModelManifest, directory: URL) async throws -> Bool { installed.contains(manifest.id) }
    func install(_ manifest: AIModelManifest, root: URL, cellular: Bool, event: @escaping @Sendable (ModelInstallationEvent) -> Void) async throws {
        if waiting { event(.waiting); try await Task.sleep(for: .seconds(30)) }
        if failOnce { failOnce = false; throw AIError.message("Not enough storage. Free some space and retry setup.") }
        for value in [0.1, 0.5, 1.0] {
            event(.downloading(value))
            try await Task.sleep(for: .milliseconds(600))
        }
        event(.verifying)
        try await Task.sleep(for: .milliseconds(600))
        installed.insert(manifest.id)
    }
}
#endif
