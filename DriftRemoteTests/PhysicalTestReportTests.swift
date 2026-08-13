import XCTest
@testable import DriftRemote

@MainActor
final class PhysicalTestReportTests: XCTestCase {
    func testFreshReportHasExactTypedUnknownDefaultsAndControllerContext() {
        let store = PhysicalTestReportStore(
            backend: MemoryPreferenceBackend(),
            controllerContext: { .init(controllerClass: .iphone, controllerOS: .init(major: 26, minor: 4, patch: 1)) }
        )

        XCTAssertEqual(store.load(), PhysicalTestReportV1(
            controllerClass: .iphone,
            controllerOS: .init(major: 26, minor: 4, patch: 1)
        ))
    }

    func testSaveNormalizesBoundsAndPersistsCanonicalJSONAtomically() throws {
        let backend = MemoryPreferenceBackend(storage: ["drift.unrelated": "keep"])
        let store = PhysicalTestReportStore(
            backend: backend,
            controllerContext: { .init(controllerClass: .ipad, controllerOS: .init(major: 26, minor: 5, patch: 0)) }
        )
        var report = PhysicalTestReportV1(controllerClass: .iphone, controllerOS: .init(major: 1, minor: 2, patch: 3))
        report.targetClass = .ipad
        report.targetOS = .version(.init(major: 26, minor: 4, patch: 1))
        report.accountCorrelation = .same
        report.association = .returning
        report.connect = .worked
        report.reconnect = .failed
        report.interruptionRecovery = .worked
        report.videoLaunch = .failed
        report.playback = .worked
        report.sleepWake = .failed
        report.videoApp = "  Safari\t  Video\r\n\r\n App  " + String(repeating: "x", count: 90)
        report.adapterTV = "  USB-C   adapter\rHotel\t TV  " + String(repeating: "y", count: 170)

        try store.save(report)

        let loaded = store.load()
        XCTAssertEqual(loaded.controllerClass, .ipad)
        XCTAssertEqual(loaded.controllerOS, .init(major: 26, minor: 5, patch: 0))
        XCTAssertEqual(loaded.targetClass, .ipad)
        XCTAssertEqual(loaded.targetOS, .version(.init(major: 26, minor: 4, patch: 1)))
        XCTAssertEqual(loaded.videoApp.count, 80)
        XCTAssertEqual(loaded.adapterTV.count, 160)
        XCTAssertFalse(loaded.videoApp.contains("\r"))
        XCTAssertFalse(loaded.videoApp.contains("\t"))
        XCTAssertFalse(loaded.videoApp.contains("\n\n"))
        XCTAssertFalse(loaded.adapterTV.contains("  "))
        XCTAssertEqual(backend.storage["drift.unrelated"] as? String, "keep")
        let stored = try XCTUnwrap(backend.storage[PhysicalTestReportStore.storageKey] as? Data)
        XCTAssertLessThanOrEqual(stored.count, PhysicalTestReportStore.maximumEncodedBytes)
        XCTAssertEqual(stored, try loaded.canonicalJSONData())
    }

    func testMalformedOversizeUnknownAndInvalidNumericDataLoadFreshWithoutDestruction() throws {
        let malformed = Data("not-json".utf8)
        let backend = MemoryPreferenceBackend(storage: [PhysicalTestReportStore.storageKey: malformed])
        let context = PhysicalTestControllerContext(controllerClass: .iphone, controllerOS: .init(major: 26, minor: 4, patch: 1))
        let store = PhysicalTestReportStore(backend: backend, controllerContext: { context })

        XCTAssertEqual(store.load(), PhysicalTestReportV1(controllerClass: .iphone, controllerOS: context.controllerOS))
        XCTAssertEqual(backend.storage[PhysicalTestReportStore.storageKey] as? Data, malformed)

        let oversized = Data(repeating: 0, count: PhysicalTestReportStore.maximumEncodedBytes + 1)
        backend.storage[PhysicalTestReportStore.storageKey] = oversized
        XCTAssertEqual(store.load(), PhysicalTestReportV1(controllerClass: .iphone, controllerOS: context.controllerOS))
        XCTAssertEqual(backend.storage[PhysicalTestReportStore.storageKey] as? Data, oversized)

        let unknownJSON = Data(#"{"accountCorrelation":"future","adapterTV":"","association":"future","connect":"future","controllerClass":"future","controllerOS":{"major":70000,"minor":1,"patch":1},"interruptionRecovery":"future","playback":"future","reconnect":"future","schemaVersion":1,"sleepWake":"future","targetClass":"future","targetOS":{"kind":"version","major":70000,"minor":1,"patch":1},"videoApp":"","videoLaunch":"future"}"#.utf8)
        backend.storage[PhysicalTestReportStore.storageKey] = unknownJSON
        let loaded = store.load()
        XCTAssertEqual(loaded.controllerClass, .iphone)
        XCTAssertEqual(loaded.controllerOS, context.controllerOS)
        XCTAssertEqual(loaded.targetClass, .unknown)
        XCTAssertEqual(loaded.targetOS, .unknown)
        XCTAssertEqual(loaded.accountCorrelation, .unknown)
        XCTAssertEqual(loaded.association, .unknown)
        XCTAssertTrue(loaded.workflowResults.allSatisfy { $0 == .unknown })
    }

    func testFutureSchemaAndOversizeSaveFailWithoutReplacingExistingBlob() throws {
        let original = Data(#"{"schemaVersion":2}"#.utf8)
        let backend = MemoryPreferenceBackend(storage: [PhysicalTestReportStore.storageKey: original])
        let store = PhysicalTestReportStore(
            backend: backend,
            controllerContext: { .init(controllerClass: .iphone, controllerOS: .init(major: 26, minor: 4, patch: 1)) },
            encoder: { _ in Data(repeating: 0, count: PhysicalTestReportStore.maximumEncodedBytes + 1) }
        )
        XCTAssertEqual(store.load().controllerClass, .iphone)
        XCTAssertEqual(backend.storage[PhysicalTestReportStore.storageKey] as? Data, original)

        let report = PhysicalTestReportV1(controllerClass: .iphone, controllerOS: .init(major: 26, minor: 4, patch: 1))
        XCTAssertThrowsError(try store.save(report))
        XCTAssertEqual(backend.storage[PhysicalTestReportStore.storageKey] as? Data, original)
    }

    func testResetRemovesOnlyReportBlob() throws {
        let backend = MemoryPreferenceBackend(storage: [
            PhysicalTestReportStore.storageKey: Data([1]),
            "drift.compatibility.pointer": "passed",
            "drift.compatibility.schemaVersion": 3
        ])
        let store = PhysicalTestReportStore(
            backend: backend,
            controllerContext: { .init(controllerClass: .iphone, controllerOS: .init(major: 26, minor: 4, patch: 1)) }
        )
        store.reset()
        XCTAssertNil(backend.storage[PhysicalTestReportStore.storageKey])
        XCTAssertEqual(backend.storage["drift.compatibility.pointer"] as? String, "passed")
        XCTAssertEqual(backend.storage["drift.compatibility.schemaVersion"] as? Int, 3)
    }
}

final class AutomaticDiagnosticReportTests: XCTestCase {
    func testAutomaticReportHasExactBoundedAllowlistedShapeAndStableBytes() throws {
        let snapshot = HIDConnectionSnapshotV1(
            sequence: 9,
            connectionEpoch: 7,
            databaseGeneration: 3,
            managerState: .poweredOn,
            databasePhase: .ready,
            databaseOrigin: .restored,
            protocolMode: .report,
            targetControl: .active,
            isAdvertising: true,
            anonymousCentralCount: 2,
            hasActiveCentral: true,
            activeSubscribedRoles: [.battery, .consumer, .reportMouse],
            baselinePendingRoles: [.consumer],
            capabilities: [.home, .scroll, .pointer],
            acceptsUserInput: false
        )
        let history = (0..<40).map { index in
            HIDDiagnosticEntry(
                sequence: UInt64(index + 1), elapsedDeciseconds: UInt32(index),
                connectionEpoch: 7, databaseGeneration: 3,
                label: .staleWorkDropped, role: .reportMouse, managerState: nil,
                protocolMode: nil, semantic: .motion, isActive: nil, count: UInt16(index)
            )
        }
        let report = AutomaticDiagnosticReportV1(
            appVersion: "1.0", buildNumber: "3", controllerClass: .iphone,
            controllerOS: .init(major: 26, minor: 4, patch: 1), snapshot: snapshot, history: history
        )

        XCTAssertEqual(report.schemaVersion, 1)
        XCTAssertEqual(report.history.count, 32)
        XCTAssertEqual(report.history.first?.sequence, 9)
        let first = try report.canonicalJSONData()
        let second = try report.canonicalJSONData()
        XCTAssertEqual(first, second)
        let json = try XCTUnwrap(String(data: first, encoding: .utf8))
        for forbidden in ["uuid", "identifier", "deviceName", "modelName", "account", "credential", "secret", "payload", "reportBytes", "wallClock"] {
            XCTAssertFalse(json.localizedCaseInsensitiveContains(forbidden), forbidden)
        }
        XCTAssertFalse(json.contains("videoApp"))
        XCTAssertFalse(json.contains("adapterTV"))
    }

    func testTextAndJSONExportsKeepUserTextSeparateAndUseExactShareBytes() throws {
        var physical = PhysicalTestReportV1(controllerClass: .ipad, controllerOS: .init(major: 26, minor: 5, patch: 0))
        physical.videoApp = "Safari"
        physical.adapterTV = "USB-C adapter / hotel TV"
        let diagnostics = AutomaticDiagnosticReportV1(
            appVersion: "1.0", buildNumber: "3", controllerClass: .ipad,
            controllerOS: .init(major: 26, minor: 5, patch: 0), snapshot: .testSnapshot(), history: []
        )
        let compatibility = Dictionary(uniqueKeysWithValues: CompatibilityCheck.allCases.map { ($0, CompatibilityResult.unverified) })
        let bundle = LocalTestReportBundle(physical: physical, compatibility: compatibility, automatic: diagnostics)

        let json = try bundle.jsonData()
        let share = try bundle.shareItem(format: .json)
        XCTAssertEqual(share.data, json)
        XCTAssertEqual(share.filename, "Drift-Remote-Test-Report.json")

        let text = try bundle.textData()
        XCTAssertEqual(try bundle.shareItem(format: .text).data, text)
        let rendered = try XCTUnwrap(String(data: text, encoding: .utf8))
        XCTAssertTrue(rendered.contains("USER-PROVIDED OBSERVATIONS"))
        XCTAssertTrue(rendered.contains("AUTOMATIC DIAGNOSTICS"))
        XCTAssertLessThan(try XCTUnwrap(rendered.range(of: "USER-PROVIDED OBSERVATIONS")).lowerBound,
                          try XCTUnwrap(rendered.range(of: "AUTOMATIC DIAGNOSTICS")).lowerBound)
    }
}
