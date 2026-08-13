import XCTest
@testable import DriftRemote

final class PreferenceStoreTests: XCTestCase {
    func testVersionThreeCompatibilityAddsScrollAndPreservesVersionTwoResults() {
        let backend = MemoryPreferenceBackend(storage: [
            "drift.compatibility.schemaVersion": 2,
            "drift.compatibility.pointer": "passed",
            "drift.compatibility.click": "failed",
            "drift.compatibility.drag": "passed",
            "drift.compatibility.back": "failed",
            "drift.compatibility.home": "passed",
            "drift.compatibility.playPause": "failed",
            "drift.compatibility.scroll": "passed"
        ])
        let store = DriftPreferences(backend: backend)

        XCTAssertEqual(store.compatibility[.pointer], .passed)
        XCTAssertEqual(store.compatibility[.click], .failed)
        XCTAssertEqual(store.compatibility[.drag], .passed)
        XCTAssertEqual(store.compatibility[.back], .failed)
        XCTAssertEqual(store.compatibility[.home], .passed)
        XCTAssertEqual(store.compatibility[.playPause], .failed)
        XCTAssertEqual(store.compatibility[.scroll], .unverified)
        XCTAssertNil(backend.storage["drift.compatibility.scroll"])
        XCTAssertEqual(backend.storage["drift.compatibility.schemaVersion"] as? Int, 3)
    }

    func testLegacyVersionOneMigrationResetsChangedChecksAndAddsScroll() {
        let backend = MemoryPreferenceBackend(storage: [
            "drift.compatibility.schemaVersion": 1,
            "drift.compatibility.pointer": "passed",
            "drift.compatibility.click": "failed",
            "drift.compatibility.drag": "passed",
            "drift.compatibility.back": "passed",
            "drift.compatibility.home": "passed",
            "drift.compatibility.playPause": "failed",
            "drift.compatibility.scroll": "failed"
        ])
        let store = DriftPreferences(backend: backend)

        XCTAssertEqual(store.compatibility[.pointer], .passed)
        XCTAssertEqual(store.compatibility[.click], .failed)
        XCTAssertEqual(store.compatibility[.back], .passed)
        XCTAssertEqual(store.compatibility[.playPause], .failed)
        XCTAssertEqual(store.compatibility[.home], .unverified)
        XCTAssertEqual(store.compatibility[.drag], .unverified)
        XCTAssertEqual(store.compatibility[.scroll], .unverified)
        XCTAssertEqual(backend.storage["drift.compatibility.schemaVersion"] as? Int, 3)
    }

    func testFutureCompatibilitySchemaIsReadOnlyAndUnknownValuesStayUnverified() {
        let backend = MemoryPreferenceBackend(storage: [
            "drift.compatibility.schemaVersion": 4,
            "drift.compatibility.pointer": "passed",
            "drift.compatibility.scroll": "maybe"
        ])
        let store = DriftPreferences(backend: backend)

        XCTAssertTrue(store.compatibility.values.allSatisfy { $0 == .unverified })
        XCTAssertEqual(store.compatibility[.scroll], .unverified)
        XCTAssertEqual(backend.storage["drift.compatibility.schemaVersion"] as? Int, 4)
    }

    func testResetResultsRemovesSevenResultKeysOnly() {
        let reportData = Data([1, 2, 3])
        let backend = MemoryPreferenceBackend(storage: [
            "drift.compatibility.schemaVersion": 3,
            "drift.onboardingCompleted": true,
            "drift.selectedTarget": "iphone",
            "drift.hadConnectedBefore": true,
            "drift.physicalTestReport.v1": reportData
        ])
        for check in CompatibilityCheck.allCases {
            backend.storage["drift.compatibility.\(check.rawValue)"] = "passed"
        }
        let store = DriftPreferences(backend: backend)

        store.resetCompatibility()

        XCTAssertEqual(CompatibilityCheck.allCases.count, 7)
        XCTAssertTrue(CompatibilityCheck.allCases.allSatisfy {
            backend.storage["drift.compatibility.\($0.rawValue)"] == nil
        })
        XCTAssertEqual(backend.storage["drift.compatibility.schemaVersion"] as? Int, 3)
        XCTAssertEqual(backend.storage["drift.onboardingCompleted"] as? Bool, true)
        XCTAssertEqual(backend.storage["drift.selectedTarget"] as? String, "iphone")
        XCTAssertEqual(backend.storage["drift.hadConnectedBefore"] as? Bool, true)
        XCTAssertEqual(backend.storage["drift.physicalTestReport.v1"] as? Data, reportData)
    }

    func testExistingPreferenceAndDisplayContractsRemainCovered() {
        let backend = MemoryPreferenceBackend()
        let store = DriftPreferences(backend: backend)
        store.onboardingCompleted = true
        store.selectedTarget = .iphone
        store.hadConnectedBefore = true
        XCTAssertTrue(store.onboardingCompleted)
        XCTAssertEqual(store.selectedTarget, .iphone)
        XCTAssertTrue(store.hadConnectedBefore)
        XCTAssertEqual(TargetKind.ipad.label, "iPad")
        XCTAssertEqual(TargetKind.iphone.label, "iPhone")
        XCTAssertEqual(CompatibilityResult.unverified.label, "Not tested yet")
        XCTAssertEqual(CompatibilityResult.passed.label, "Worked on this device")
        XCTAssertEqual(CompatibilityResult.failed.label, "Didn’t work on this device")
    }

    func testFreshInstallMigratesSchemaAndDefaults() {
        let backend = MemoryPreferenceBackend()
        let store = DriftPreferences(backend: backend)
        XCTAssertFalse(store.onboardingCompleted)
        XCTAssertEqual(store.selectedTarget, .ipad)
        XCTAssertFalse(store.hadConnectedBefore)
        XCTAssertEqual(store.compatibility, Dictionary(uniqueKeysWithValues: CompatibilityCheck.allCases.map { ($0, .unverified) }))
        XCTAssertEqual(backend.storage["drift.compatibility.schemaVersion"] as? Int, 2)
    }

    func testLegacyMigrationPreservesStillValidChecksAndResetsChangedOnes() {
        let backend = MemoryPreferenceBackend(storage: [
            "drift.compatibility.pointer": "passed",
            "drift.compatibility.click": "failed",
            "drift.compatibility.back": "passed",
            "drift.compatibility.home": "passed",
            "drift.compatibility.playPause": "failed",
            "drift.compatibility.drag": "passed",
            "drift.unrelated": "keep"
        ])
        let store = DriftPreferences(backend: backend)

        XCTAssertEqual(store.compatibility[.pointer], .passed)
        XCTAssertEqual(store.compatibility[.click], .failed)
        XCTAssertEqual(store.compatibility[.back], .passed)
        XCTAssertEqual(store.compatibility[.playPause], .failed)
        XCTAssertEqual(store.compatibility[.home], .unverified)
        XCTAssertEqual(store.compatibility[.drag], .unverified)
        XCTAssertNil(backend.storage["drift.compatibility.home"])
        XCTAssertNil(backend.storage["drift.compatibility.drag"])
        XCTAssertEqual(backend.storage["drift.compatibility.schemaVersion"] as? Int, 2)
        XCTAssertEqual(backend.storage["drift.unrelated"] as? String, "keep")
    }

    func testEachValidLegacyResultSurvivesForUnchangedChecks() {
        for result in CompatibilityResult.allCases {
            for check in [CompatibilityCheck.pointer, .click, .back, .playPause] {
                let backend = MemoryPreferenceBackend(storage: ["drift.compatibility.\(check.rawValue)": result.rawValue])
                let store = DriftPreferences(backend: backend)
                XCTAssertEqual(store.compatibility[check], result)
            }
        }
    }

    func testMigrationIsIdempotentAndBuildTwoResultsPersist() {
        let backend = MemoryPreferenceBackend(storage: ["drift.compatibility.home": "passed"])
        let store = DriftPreferences(backend: backend)
        XCTAssertEqual(store.compatibility[.home], .unverified)
        store.setCompatibility(.failed, for: .home)
        store.setCompatibility(.passed, for: .drag)
        XCTAssertEqual(store.compatibility[.home], .failed)
        XCTAssertEqual(store.compatibility[.drag], .passed)
    }

    func testWritesExactKeysAndResetRemovesOnlyCompatibility() {
        let backend = MemoryPreferenceBackend(storage: ["drift.unrelated": "keep"])
        let store = DriftPreferences(backend: backend)
        store.setCompatibility(.passed, for: .back)
        store.setCompatibility(.failed, for: .drag)
        store.resetCompatibility()
        XCTAssertEqual(store.compatibility.values.filter { $0 != .unverified }.count, 0)
        XCTAssertTrue(CompatibilityCheck.allCases.allSatisfy { backend.storage["drift.compatibility.\($0.rawValue)"] == nil })
        XCTAssertEqual(backend.storage["drift.compatibility.schemaVersion"] as? Int, 2)
        XCTAssertEqual(backend.storage["drift.unrelated"] as? String, "keep")
    }

    func testWrongTypeAndOutOfDomainReadAsDefaults() {
        let backend = MemoryPreferenceBackend(storage: [
            "drift.onboardingCompleted": "yes",
            "drift.selectedTarget": "mac",
            "drift.compatibility.schemaVersion": "two",
            "drift.compatibility.click": "maybe"
        ])
        let store = DriftPreferences(backend: backend)
        XCTAssertFalse(store.onboardingCompleted)
        XCTAssertEqual(store.selectedTarget, .ipad)
        XCTAssertEqual(store.compatibility[.click], .unverified)
        XCTAssertEqual(backend.storage["drift.compatibility.schemaVersion"] as? Int, 2)
    }
}
