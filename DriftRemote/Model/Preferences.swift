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

enum TargetKind: String, CaseIterable {
    case ipad
    case iphone

    var label: String { self == .ipad ? "iPad" : "iPhone" }
}

enum CompatibilityResult: String, CaseIterable {
    case unverified
    case passed
    case failed

    var label: String {
        switch self {
        case .unverified: "Not tested yet"
        case .passed: "Worked on this device"
        case .failed: "Didn’t work on this device"
        }
    }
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

    var compatibility: [RemoteCapability: CompatibilityResult] {
        Dictionary(uniqueKeysWithValues: RemoteCapability.allCases.map { capability in
            let key = Self.compatibilityKey(for: capability)
            let value = (backend.object(forKey: key) as? String).flatMap(CompatibilityResult.init(rawValue:)) ?? .unverified
            return (capability, value)
        })
    }

    func setCompatibility(_ result: CompatibilityResult, for capability: RemoteCapability) {
        backend.set(result.rawValue, forKey: Self.compatibilityKey(for: capability))
    }

    func resetCompatibility() {
        RemoteCapability.allCases.forEach { backend.removeObject(forKey: Self.compatibilityKey(for: $0)) }
    }

    static func compatibilityKey(for capability: RemoteCapability) -> String {
        "drift.compatibility.\(capability.rawValue)"
    }
}
