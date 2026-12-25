import XCTest
@testable import DriftRemote

final class PreferenceStoreTests: XCTestCase {
    func testDefaultsAndWhatIsRemembered() {
        let backend = MemoryPreferenceBackend()
        let store = DriftPreferences(backend: backend)
        XCTAssertFalse(store.onboardingCompleted)
        XCTAssertEqual(store.selectedTarget, .ipad)
        XCTAssertFalse(store.hadConnectedBefore)
        XCTAssertFalse(store.gesturesLearned)
        XCTAssertFalse(store.buttonsOnLeft)

        store.onboardingCompleted = true
        store.selectedTarget = .iphone
        store.hadConnectedBefore = true
        store.gesturesLearned = true
        store.buttonsOnLeft = true
        let again = DriftPreferences(backend: backend)
        XCTAssertTrue(again.onboardingCompleted)
        XCTAssertEqual(again.selectedTarget, .iphone)
        XCTAssertTrue(again.hadConnectedBefore)
        XCTAssertTrue(again.gesturesLearned)
        XCTAssertTrue(again.buttonsOnLeft)
    }

    func testValuesOfTheWrongTypeReadAsDefaults() {
        let store = DriftPreferences(backend: MemoryPreferenceBackend(storage: [
            "drift.onboardingCompleted": "yes", "drift.selectedTarget": "mac",
        ]))
        XCTAssertFalse(store.onboardingCompleted)
        XCTAssertEqual(store.selectedTarget, .ipad)
    }

    func testTheOldTestScreensLeaveNothingBehindAndTheirOwnersKeepTheirSetup() {
        let backend = MemoryPreferenceBackend(storage: [
            "drift.compatibility.schemaVersion": 3,
            "drift.compatibility.home": "failed",
            "drift.compatibility.playPause": "passed",
            "drift.physicalTestReport.v1": Data([1]),
            "drift.onboardingCompleted": true,
            "drift.hadConnectedBefore": true,
        ])
        DriftPreferences(backend: backend).removeRetired()
        XCTAssertEqual(Set(backend.storage.keys), ["drift.onboardingCompleted", "drift.hadConnectedBefore"])
    }
}
