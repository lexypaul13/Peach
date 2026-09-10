import Foundation
import Observation

@MainActor protocol OnboardingPersisting {
    func load() -> Int?
    func save(_ step: Int)
}

@MainActor struct OnboardingPreferences: OnboardingPersisting {
    let defaults: UserDefaults
    private let key = "Peach.onboarding.v1.step"
    func load() -> Int? { defaults.object(forKey: key) as? Int }
    func save(_ step: Int) { defaults.set(step, forKey: key) }
}

/// Written before opening the database, so a partially completed first launch
/// cannot be mistaken for an installation that predates onboarding.
@MainActor @Observable final class OnboardingStore {
    private(set) var step: Int
    @ObservationIgnored private let persistence: any OnboardingPersisting
    var isComplete: Bool { step == 4 }
    init(persistence: any OnboardingPersisting, libraryExisted: Bool) {
        self.persistence = persistence
        if let saved = persistence.load() { step = (0...4).contains(saved) ? saved : 3 }
        else { step = libraryExisted ? 4 : 0 }
        persistence.save(step)
    }
    func next() { set(min(3, step + 1)) }
    func back() { set(max(0, step - 1)) }
    func complete(aiReady: Bool) {
        guard aiReady, step == 3 else { return }
        set(4)
    }
    private func set(_ value: Int) {
        guard !isComplete else { return }
        step = value
        persistence.save(value)
    }
}
