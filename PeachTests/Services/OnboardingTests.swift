import Foundation
import Observation
import Testing
@testable import Peach

struct DownloadTimeEstimateTests {
    @Test func waitsForMeasuredTransferAndDoesNotCountResumedBytesAsNewTransfer() {
        var estimate = DownloadTimeEstimate()
        estimate.record(0.5, at: 0)
        estimate.record(0.6, at: 2)
        #expect(estimate.remaining == nil)
        estimate.record(0.7, at: 10)
        #expect(abs((estimate.remaining ?? 0) - 15) < 0.001)
        #expect(estimate.remaining(at: 21) == nil)
        estimate.reset()
        #expect(estimate.remaining == nil)
        estimate.record(0.7, at: 30)
        #expect(estimate.remaining == nil)
        estimate.record(1, at: 40)
        #expect(estimate.remaining == nil)
    }
    @Test func invalidSamplesAndRestartDoNotCreateMisleadingEstimates() {
        var estimate = DownloadTimeEstimate()
        estimate.record(.nan, at: 0)
        estimate.record(0.5, at: 10)
        #expect(estimate.remaining == nil)
        estimate.record(0.4, at: 20)
        #expect(estimate.remaining == nil)
        estimate.record(0.4, at: 30)
        #expect(estimate.remaining == nil)
    }
}

@MainActor private final class FakeMicrophonePermission: MicrophonePermissionServing {
    var status: MicrophoneAccess = .undetermined
    var requests = 0
    var response: CheckedContinuation<Bool, Never>?
    func request() async -> Bool {
        requests += 1
        return await withCheckedContinuation { response = $0 }
    }
}

@MainActor struct OnboardingMicrophoneTests {
    @Test func asksOnlyOnUserActionAndIgnoresDuplicateRequests() async {
        let service = FakeMicrophonePermission()
        let model = MicrophonePermissionModel(service: service)
        model.refresh()
        #expect(service.requests == 0)
        let first = Task { await model.request() }
        while service.response == nil { await Task.yield() }
        #expect(model.requesting)
        await model.request()
        #expect(service.requests == 1)
        service.status = .granted
        service.response?.resume(returning: true)
        await first.value
        #expect(model.status == .granted)
        #expect(!model.requesting)
        await model.request()
        #expect(service.requests == 1)
    }
    @Test func deniedAndRestrictedDoNotPromptAndSettingsChangesRefresh() async {
        let service = FakeMicrophonePermission()
        service.status = .denied
        let model = MicrophonePermissionModel(service: service)
        await model.request()
        #expect(service.requests == 0)
        #expect(model.status == .denied)
        service.status = .restricted
        await model.request()
        #expect(service.requests == 0)
        #expect(model.status == .restricted)
        service.status = .granted
        model.refresh()
        #expect(model.status == .granted)
    }
}

@MainActor private final class MemoryOnboardingPreferences: OnboardingPersisting {
    var value: Int?
    func load() -> Int? { value }
    func save(_ step: Int) { value = step }
}

@MainActor struct OnboardingTests {
    @Test func newInstallIsMarkedBeforeDatabaseCreationAndCannotSkipSetup() {
        let persistence = MemoryOnboardingPreferences()
        let fresh = OnboardingStore(persistence: persistence, libraryExisted: false)
        #expect(persistence.value == 0)
        let reopened = OnboardingStore(persistence: persistence, libraryExisted: true)
        #expect(reopened.step == 0)
        fresh.next(); fresh.next(); fresh.next(); fresh.next()
        #expect(fresh.step == 3)
        fresh.complete(aiReady: false)
        #expect(!fresh.isComplete)
        fresh.complete(aiReady: true)
        #expect(OnboardingStore(persistence: persistence, libraryExisted: true).isComplete)
    }
    @Test func existingLibraryBypassesOnboardingAndBackPositionPersists() {
        let legacy = OnboardingStore(persistence: MemoryOnboardingPreferences(), libraryExisted: true)
        #expect(legacy.isComplete)
        legacy.back(); #expect(legacy.isComplete)
        let preferences = MemoryOnboardingPreferences()
        let fresh = OnboardingStore(persistence: preferences, libraryExisted: false)
        fresh.next(); fresh.next(); fresh.back()
        #expect(OnboardingStore(persistence: preferences, libraryExisted: true).step == 1)
    }
    @Test func invalidSavedStateRequiresSetupRatherThanUnlockingTheLibrary() {
        let preferences = MemoryOnboardingPreferences(); preferences.value = 900
        #expect(OnboardingStore(persistence: preferences, libraryExisted: true).step == 3)
    }
    @Test func existingUserWithMissingModelsCanReadMeetingsAndOpenSetupFromChat() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let files = try LocalFileStore(root: root)
        let dependencies = AppDependencies.preview()
        let repository = InMemoryMeetingLibraryRepository(snapshot: TestFixtures.snapshot())
        let model = PeachAppViewModel(repository: repository, processor: dependencies.processor,
            dateProvider: dependencies.dateProvider, assistantService: dependencies.assistantService, localFiles: files)
        let installer = try #require(model.aiCoordinator?.installer)
        await installer.check()
        #expect(model.needsAISetup)
        #expect(!model.meetings.isEmpty)
        model.openChat()
        #expect(model.isAISetupPresented)
        #expect(!model.isChatPresented)
        model.isAISetupPresented = false
        #expect(model.meetings == repository.snapshot.meetings)
        await model.meetingChat?.waitForLibraryUpdate()
    }
}

@MainActor private final class FakeInstallationService: AIInstallationServing {
    var installed: Set<String> = []
    var unsupported: String?
    var failure: String?
    var invalid = false
    var stall = false
    var downloads: [String] = []
    var cellular: [Bool] = []
    var lastEvent: (@Sendable (ModelInstallationEvent) -> Void)?
    func unavailableReason() async -> String? { unsupported }
    func speechInstalled() async -> Bool { installed.contains("speech") }
    func installSpeech(progress: @escaping (Progress?) -> Void) async throws { installed.insert("speech") }
    func validate(_ manifest: AIModelManifest, directory: URL) async throws -> Bool { !invalid && installed.contains(manifest.id) }
    func install(_ manifest: AIModelManifest, root: URL, cellular: Bool, event: @escaping @Sendable (ModelInstallationEvent) -> Void) async throws {
        downloads.append(manifest.id); self.cellular.append(cellular); lastEvent = event
        if let failure { throw AIError.message(failure) }
        event(stall ? .waiting : .downloading(0.5))
        if stall { try await Task.sleep(for: .seconds(30)) }
        event(.verifying)
        installed.insert(manifest.id)
    }
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct AISetupTests {
    private func make(_ service: FakeInstallationService) throws -> (AIModelInstaller, URL) {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let manifests = ["speakers", "qwen"].map { AIModelManifest(id: $0, repository: "test", revision: "1", files: []) }
        return (try AIModelInstaller(root: root, manifests: manifests, service: service), root)
    }
    private func idle(_ installer: AIModelInstaller) async {
        while installer.busy {
            await withCheckedContinuation { continuation in
                withObservationTracking { _ = installer.busy } onChange: { continuation.resume() }
            }
        }
    }
    @Test func checksNeverDownloadAndOnlyVerifiedComponentsUnlockContinue() async throws {
        let service = FakeInstallationService()
        let (installer, root) = try make(service)
        defer { try? FileManager.default.removeItem(at: root) }
        await installer.check()
        #expect(service.downloads.isEmpty)
        #expect(installer.canInstall && !installer.canContinue)
        installer.install(); installer.install()
        await idle(installer)
        #expect(installer.canContinue)
        #expect(service.downloads == ["speakers", "qwen"])
        #expect(service.cellular == [false, false])
        await installer.check()
        #expect(installer.canContinue)
        #expect(service.downloads.count == 2)
    }
    @Test func unsupportedDeviceCannotDownloadOrContinue() async throws {
        let service = FakeInstallationService(); service.unsupported = "Unsupported device"
        let (installer, root) = try make(service)
        defer { try? FileManager.default.removeItem(at: root) }
        await installer.check(); installer.install()
        #expect(installer.phase == .unavailable)
        #expect(!installer.canInstall && !installer.canContinue)
        #expect(service.downloads.isEmpty)
    }
    @Test func failedDownloadsCanRetryAndPreserveAlreadyVerifiedComponents() async throws {
        let service = FakeInstallationService(); service.installed = ["speech", "speakers"]
        service.failure = "Free more storage"
        let (installer, root) = try make(service)
        defer { try? FileManager.default.removeItem(at: root) }
        await installer.check(); installer.install(); await idle(installer)
        #expect(installer.phase == .failed && !installer.canContinue)
        #expect(installer.ready == ["speech", "speakers"])
        service.failure = nil; installer.allowCellular = true
        installer.install(); await idle(installer)
        #expect(installer.canContinue)
        #expect(service.downloads == ["qwen", "qwen"])
        #expect(service.cellular == [false, true])
    }
    @Test func corruptedInstallationDoesNotUnlockContinue() async throws {
        let service = FakeInstallationService(); service.invalid = true
        let (installer, root) = try make(service)
        defer { try? FileManager.default.removeItem(at: root) }
        await installer.check(); installer.install(); await idle(installer)
        #expect(installer.phase == .failed)
        #expect(!installer.canContinue && !installer.ready.contains("speakers"))
        service.invalid = false
        installer.install(); await idle(installer)
        #expect(installer.canContinue)
    }
    @Test func backgroundCancellationWaitsForReleaseAndIgnoresLateProgress() async throws {
        let service = FakeInstallationService(); service.stall = true
        let (installer, root) = try make(service)
        defer { try? FileManager.default.removeItem(at: root) }
        await installer.check(); installer.install()
        while installer.phase != .waiting { await Task.yield() }
        #expect(installer.status == "Waiting for Wi-Fi")
        installer.pauseForBackground()
        #expect(installer.phase == .pausing && !installer.canInstall)
        await idle(installer)
        service.lastEvent?(.downloading(1))
        await Task.yield()
        #expect(installer.phase == .paused && !installer.canContinue)
        #expect(installer.ready.contains("speech"))
        service.stall = false
        installer.install(); await idle(installer)
        #expect(installer.canContinue)
    }
}
