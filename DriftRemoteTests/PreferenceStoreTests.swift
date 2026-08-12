import XCTest
@testable import DriftRemote

final class PreferenceStoreTests: XCTestCase {
    func testDefaultsAndAllowedValues() {
        let backend = MemoryPreferenceBackend()
        let store = DriftPreferences(backend: backend)
        XCTAssertFalse(store.onboardingCompleted)
        XCTAssertEqual(store.selectedTarget, .ipad)
        XCTAssertFalse(store.hadConnectedBefore)
        XCTAssertEqual(store.compatibility[.pointer], .unverified)
    }

    func testWritesExactKeysAndResetRemovesOnlyCompatibility() {
        let backend = MemoryPreferenceBackend()
        let store = DriftPreferences(backend: backend)
        store.onboardingCompleted = true
        store.selectedTarget = .iphone
        store.setCompatibility(.passed, for: .back)
        store.resetCompatibility()
        XCTAssertEqual(backend.storage["drift.onboardingCompleted"] as? Bool, true)
        XCTAssertEqual(backend.storage["drift.selectedTarget"] as? String, "iphone")
        XCTAssertNil(backend.storage["drift.compatibility.back"])
    }

    func testWrongTypeAndOutOfDomainReadAsDefaults() {
        let backend = MemoryPreferenceBackend(storage: [
            "drift.onboardingCompleted": "yes",
            "drift.selectedTarget": "mac",
            "drift.compatibility.click": "maybe"
        ])
        let store = DriftPreferences(backend: backend)
        XCTAssertFalse(store.onboardingCompleted)
        XCTAssertEqual(store.selectedTarget, .ipad)
        XCTAssertEqual(store.compatibility[.click], .unverified)
    }
}
