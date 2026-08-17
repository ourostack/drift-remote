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

enum CompatibilityResult: String, CaseIterable, Codable, Sendable {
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

enum CompatibilityCheck: String, CaseIterable, Hashable, Codable, Sendable {
    case pointer
    case click
    case drag
    case scroll
    case back
    case home
    case playPause
}

struct DriftPreferences {
    private let backend: PreferenceBackend

    private static let compatibilitySchemaKey = "drift.compatibility.schemaVersion"
    private static let compatibilitySchemaVersion = 3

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

    var compatibility: [CompatibilityCheck: CompatibilityResult] {
        guard migrateCompatibilityIfNeeded() else {
            return Dictionary(uniqueKeysWithValues: CompatibilityCheck.allCases.map { ($0, .unverified) })
        }
        return Dictionary(uniqueKeysWithValues: CompatibilityCheck.allCases.map { check in
            let key = Self.compatibilityKey(for: check)
            let value = (backend.object(forKey: key) as? String).flatMap(CompatibilityResult.init(rawValue:)) ?? .unverified
            return (check, value)
        })
    }

    func setCompatibility(_ result: CompatibilityResult, for check: CompatibilityCheck) {
        guard migrateCompatibilityIfNeeded() else { return }
        backend.set(result.rawValue, forKey: Self.compatibilityKey(for: check))
    }

    func resetCompatibility() {
        _ = migrateCompatibilityIfNeeded()
        CompatibilityCheck.allCases.forEach { backend.removeObject(forKey: Self.compatibilityKey(for: $0)) }
    }

    static func compatibilityKey(for check: CompatibilityCheck) -> String {
        "drift.compatibility.\(check.rawValue)"
    }

    @discardableResult
    private func migrateCompatibilityIfNeeded() -> Bool {
        let version = backend.object(forKey: Self.compatibilitySchemaKey) as? Int
        if let version, version > Self.compatibilitySchemaVersion { return false }
        guard version != Self.compatibilitySchemaVersion else { return true }
        if version == 2 {
            backend.removeObject(forKey: Self.compatibilityKey(for: .scroll))
        } else {
            backend.removeObject(forKey: Self.compatibilityKey(for: .home))
            backend.removeObject(forKey: Self.compatibilityKey(for: .drag))
            backend.removeObject(forKey: Self.compatibilityKey(for: .scroll))
        }
        backend.set(Self.compatibilitySchemaVersion, forKey: Self.compatibilitySchemaKey)
        return true
    }
}
