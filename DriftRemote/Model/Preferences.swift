import Foundation

protocol PreferenceBackend: AnyObject {
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
    func removeObject(forKey key: String)
}

extension UserDefaults: PreferenceBackend {}

final class MemoryPreferenceBackend: PreferenceBackend {
    var storage: [String: Any]

    init(storage: [String: Any] = [:]) {
        self.storage = storage
    }

    func object(forKey key: String) -> Any? { storage[key] }
    func set(_ value: Any?, forKey key: String) { storage[key] = value }
    func removeObject(forKey key: String) { storage.removeValue(forKey: key) }
}

enum TargetKind: String, CaseIterable, Codable, Sendable {
    case ipad
    case iphone

    var label: String { self == .ipad ? "iPad" : "iPhone" }
}

struct DriftPreferences {
    private let backend: PreferenceBackend

    init(backend: PreferenceBackend = UserDefaults.standard) {
        self.backend = backend
    }

    var onboardingCompleted: Bool {
        get { backend.object(forKey: "drift.onboardingCompleted") as? Bool ?? false }
        nonmutating set { backend.set(newValue, forKey: "drift.onboardingCompleted") }
    }

    var selectedTarget: TargetKind {
        get {
            guard let raw = backend.object(forKey: "drift.selectedTarget") as? String else { return .ipad }
            return TargetKind(rawValue: raw) ?? .ipad
        }
        nonmutating set { backend.set(newValue.rawValue, forKey: "drift.selectedTarget") }
    }

    var hadConnectedBefore: Bool {
        get { backend.object(forKey: "drift.hadConnectedBefore") as? Bool ?? false }
        nonmutating set { backend.set(newValue, forKey: "drift.hadConnectedBefore") }
    }

    /// The device that last accepted Drift, by the identifier CoreBluetooth made up for this app. It means nothing
    /// anywhere else.
    var lastDevice: UUID? {
        get { (backend.object(forKey: "drift.lastDevice") as? String).flatMap(UUID.init) }
        nonmutating set { backend.set(newValue?.uuidString, forKey: "drift.lastDevice") }
    }

    /// The person has moved the pointer or opened something, so the trackpad no longer needs to say how.
    var gesturesLearned: Bool {
        get { backend.object(forKey: "drift.gesturesLearned") as? Bool ?? false }
        nonmutating set { backend.set(newValue, forKey: "drift.gesturesLearned") }
    }

    /// Where the buttons stand beside the trackpad: true puts them on the left.
    var buttonsOnLeft: Bool {
        get { backend.object(forKey: "drift.buttonsOnLeft") as? Bool ?? false }
        nonmutating set { backend.set(newValue, forKey: "drift.buttonsOnLeft") }
    }

    /// Clears what the What Works and Test Report screens kept, which Drift had until 1.2.
    func removeRetired() {
        let checks = ["pointer", "click", "drag", "scroll", "back", "home", "playPause", "schemaVersion"]
        for key in checks.map({ "drift.compatibility.\($0)" }) + ["drift.physicalTestReport.v1"]
        where backend.object(forKey: key) != nil {
            backend.removeObject(forKey: key)
        }
    }
}
