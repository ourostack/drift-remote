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

    func testUnknownTypedValuesDecodeAsUnknownWithoutDiscardingValidReportContext() throws {
        let json = Data(#"{"accountCorrelation":"future","adapterTV":"TV","association":"future","connect":"future","controllerClass":"iphone","controllerOS":{"major":26,"minor":4,"patch":1},"interruptionRecovery":"future","playback":"future","reconnect":"future","schemaVersion":1,"sleepWake":"future","targetClass":"future","targetOS":{"kind":"future"},"videoApp":"Safari","videoLaunch":"future"}"#.utf8)

        let report = try JSONDecoder().decode(PhysicalTestReportV1.self, from: json)

        XCTAssertEqual(report.controllerClass, .iphone)
        XCTAssertEqual(report.controllerOS, .init(major: 26, minor: 4, patch: 1))
        XCTAssertEqual(report.targetClass, .unknown)
        XCTAssertEqual(report.targetOS, .unknown)
        XCTAssertEqual(report.accountCorrelation, .unknown)
        XCTAssertEqual(report.association, .unknown)
        XCTAssertTrue(report.workflowResults.allSatisfy { $0 == .unknown })
        XCTAssertEqual(report.videoApp, "Safari")
        XCTAssertEqual(report.adapterTV, "TV")
    }

    func testNumericAndTargetOSDecodingRejectsEveryOutOfRangeShape() throws {
        for json in [
            #"{"major":-1,"minor":0,"patch":0}"#,
            #"{"major":0,"minor":70000,"patch":0}"#,
            #"{"major":0,"minor":0,"patch":70000}"#
        ] {
            XCTAssertThrowsError(try JSONDecoder().decode(NumericOSVersion.self, from: Data(json.utf8)))
        }
        XCTAssertEqual(
            try JSONDecoder().decode(NumericOSVersion.self, from: Data(#"{"major":65535,"minor":65535,"patch":65535}"#.utf8)),
            .init(major: .max, minor: .max, patch: .max)
        )

        for json in [
            #"{"kind":"unknown"}"#,
            #"{"kind":"version","minor":1,"patch":1}"#,
            #"{"kind":"version","major":-1,"minor":1,"patch":1}"#,
            #"{"kind":"version","major":1,"minor":70000,"patch":1}"#,
            #"{"kind":"version","major":1,"minor":1,"patch":70000}"#
        ] {
            XCTAssertEqual(
                try JSONDecoder().decode(TargetOSVersion.self, from: Data(json.utf8)),
                .unknown
            )
        }
    }

    func testDefaultControllerContextIsTypedAndNumericallyBounded() {
        let report = PhysicalTestReportStore(backend: MemoryPreferenceBackend()).load()

        XCTAssertTrue([ControllerDeviceClass.iphone, .ipad].contains(report.controllerClass))
        XCTAssertGreaterThan(report.controllerOS.major, 0)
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

    func testExactSizeSaveSucceedsAndEncoderFailureLeavesExistingBlobUntouched() throws {
        let backend = MemoryPreferenceBackend()
        let context = PhysicalTestControllerContext(
            controllerClass: .iphone,
            controllerOS: .init(major: 26, minor: 4, patch: 1)
        )
        let exact = Data(repeating: 0x5A, count: PhysicalTestReportStore.maximumEncodedBytes)
        let exactStore = PhysicalTestReportStore(
            backend: backend,
            controllerContext: { context },
            encoder: { _ in exact }
        )
        let report = PhysicalTestReportV1(controllerClass: .ipad, controllerOS: .init(major: 1, minor: 2, patch: 3))

        try exactStore.save(report)
        XCTAssertEqual(backend.storage[PhysicalTestReportStore.storageKey] as? Data, exact)

        let failingStore = PhysicalTestReportStore(
            backend: backend,
            controllerContext: { context },
            encoder: { _ in throw CocoaError(.fileWriteUnknown) }
        )
        XCTAssertThrowsError(try failingStore.save(report))
        XCTAssertEqual(backend.storage[PhysicalTestReportStore.storageKey] as? Data, exact)
    }

    func testNormalizationCountsExtendedGraphemeClusters() throws {
        let backend = MemoryPreferenceBackend()
        let store = PhysicalTestReportStore(
            backend: backend,
            controllerContext: { .init(controllerClass: .iphone, controllerOS: .init(major: 26, minor: 4, patch: 1)) }
        )
        var report = PhysicalTestReportV1(controllerClass: .iphone, controllerOS: .init(major: 26, minor: 4, patch: 1))
        report.videoApp = String(repeating: "👩🏽‍💻", count: 81)
        report.adapterTV = String(repeating: "🏨", count: 161)

        try store.save(report)

        XCTAssertEqual(store.load().videoApp.count, 80)
        XCTAssertEqual(store.load().adapterTV.count, 160)
    }

    func testCanonicalJSONPinsLockedSemanticFieldOrderAndEveryEnumRoundTrips() throws {
        var representative = PhysicalTestReportV1(
            controllerClass: .ipad,
            controllerOS: .init(major: 26, minor: 5, patch: 0)
        )
        representative.targetClass = .iphone
        representative.targetOS = .version(.init(major: 26, minor: 4, patch: 1))
        representative.accountCorrelation = .different
        representative.association = .fresh
        representative.connect = .worked
        representative.reconnect = .failed
        representative.interruptionRecovery = .unknown
        representative.videoLaunch = .worked
        representative.playback = .failed
        representative.sleepWake = .unknown
        representative.videoApp = "Safari"
        representative.adapterTV = "USB-C adapter / hotel TV"
        let expected = #"{"schemaVersion":1,"controllerClass":"ipad","controllerOS":{"major":26,"minor":5,"patch":0},"targetClass":"iphone","targetOS":{"kind":"version","major":26,"minor":4,"patch":1},"accountCorrelation":"different","association":"fresh","connect":"worked","reconnect":"failed","interruptionRecovery":"unknown","videoLaunch":"worked","playback":"failed","sleepWake":"unknown","videoApp":"Safari","adapterTV":"USB-C adapter / hotel TV"}"#

        XCTAssertEqual(String(decoding: try representative.canonicalJSONData(), as: UTF8.self), expected)

        var second = PhysicalTestReportV1(controllerClass: .iphone, controllerOS: .init(major: 1, minor: 2, patch: 3))
        second.targetClass = .ipad
        second.accountCorrelation = .same
        second.association = .returning
        var third = PhysicalTestReportV1(controllerClass: .iphone, controllerOS: .init(major: 0, minor: 0, patch: 0))
        third.targetClass = .unknown
        third.targetOS = .unknown
        third.accountCorrelation = .unknown
        third.association = .unknown

        for report in [representative, second, third] {
            let bytes = try report.canonicalJSONData()
            XCTAssertEqual(try JSONDecoder().decode(PhysicalTestReportV1.self, from: bytes), report.normalized())
        }
        XCTAssertEqual(Set([representative, second, third].map(\.controllerClass.rawValue)), Set(ControllerDeviceClass.allCases.map(\.rawValue)))
        XCTAssertEqual(Set([representative, second, third].map(\.targetClass.rawValue)), Set(TargetDeviceClass.allCases.map(\.rawValue)))
        XCTAssertEqual(Set([representative, second, third].map(\.accountCorrelation.rawValue)), Set(AccountCorrelation.allCases.map(\.rawValue)))
        XCTAssertEqual(Set([representative, second, third].map(\.association.rawValue)), Set(AssociationKind.allCases.map(\.rawValue)))
        XCTAssertEqual(Set(representative.workflowResults.map(\.rawValue)), Set(WorkflowResult.allCases.map(\.rawValue)))
    }

    func testTargetOSCodableEncodingPinsUnknownAndVersionShapes() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        XCTAssertEqual(
            String(decoding: try encoder.encode(TargetOSVersion.unknown), as: UTF8.self),
            #"{"kind":"unknown"}"#
        )
        XCTAssertEqual(
            String(
                decoding: try encoder.encode(TargetOSVersion.version(.init(major: 26, minor: 4, patch: 1))),
                as: UTF8.self
            ),
            #"{"kind":"version","major":26,"minor":4,"patch":1}"#
        )
    }

    func testTargetOSDraftPreservesPartialStructuredInputUntilCompleteOrFullyCleared() {
        var draft = TargetOSDraft(.unknown)
        XCTAssertEqual(draft.components, ["", "", ""])

        XCTAssertNil(draft.update(component: 0, value: " 26 "))
        XCTAssertNil(draft.update(component: 1, value: "4"))
        XCTAssertEqual(
            draft.update(component: 2, value: "1"),
            .version(.init(major: 26, minor: 4, patch: 1))
        )
        XCTAssertEqual(draft.components, ["26", "4", "1"])

        XCTAssertNil(draft.update(component: 2, value: "70000"))
        XCTAssertNil(draft.update(component: 2, value: ""))
        XCTAssertNil(draft.update(component: 1, value: ""))
        XCTAssertEqual(draft.update(component: 0, value: ""), .unknown)
        XCTAssertEqual(draft.components, ["", "", ""])

        XCTAssertEqual(
            TargetOSDraft(.version(.init(major: 17, minor: 6, patch: 2))).components,
            ["17", "6", "2"]
        )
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

    func testAutomaticBoundsAndSortsStringsAndHistoryDeterministically() {
        let history = (1...40).reversed().map {
            HIDDiagnosticEntry(
                sequence: UInt64($0), elapsedDeciseconds: UInt32($0),
                connectionEpoch: 1, databaseGeneration: 1,
                label: .managerChanged, role: nil, managerState: .poweredOn,
                protocolMode: nil, semantic: nil, isActive: nil, count: nil
            )
        }
        let report = AutomaticDiagnosticReportV1(
            appVersion: String(repeating: "📱", count: 40),
            buildNumber: String(repeating: "3", count: 40),
            controllerClass: .iphone,
            controllerOS: .init(major: 26, minor: 4, patch: 1),
            snapshot: .testSnapshot(),
            history: history
        )

        XCTAssertEqual(report.appVersion.count, 32)
        XCTAssertEqual(report.buildNumber.count, 32)
        XCTAssertEqual(report.history.map(\.sequence), Array(9...40).map(UInt64.init))
    }

    func testMissingCompatibilityDefaultsInCanonicalOrderAndUserTextNeverEntersAutomaticSection() throws {
        var physical = PhysicalTestReportV1(controllerClass: .iphone, controllerOS: .init(major: 26, minor: 4, patch: 1))
        physical.videoApp = #"uuid \"identifier\" account"#
        physical.adapterTV = "credential\\secret\nreportBytes"
        let automatic = AutomaticDiagnosticReportV1(
            appVersion: "1.0", buildNumber: "3", controllerClass: .iphone,
            controllerOS: .init(major: 26, minor: 4, patch: 1), snapshot: .testSnapshot(), history: []
        )
        let bundle = LocalTestReportBundle(
            physical: physical,
            compatibility: [.pointer: .passed],
            automatic: automatic
        )

        XCTAssertEqual(bundle.userProvidedObservations.compatibility.map(\.check), CompatibilityCheck.allCases)
        XCTAssertEqual(bundle.userProvidedObservations.compatibility.first?.result, .passed)
        XCTAssertTrue(bundle.userProvidedObservations.compatibility.dropFirst().allSatisfy { $0.result == .unverified })
        let automaticJSON = try XCTUnwrap(String(data: bundle.automaticDiagnostics.canonicalJSONData(), encoding: .utf8))
        for forbidden in ["uuid", "identifier", "account", "credential", "secret", "reportBytes"] {
            XCTAssertFalse(automaticJSON.localizedCaseInsensitiveContains(forbidden), forbidden)
        }
        let wholeData = try bundle.jsonData()
        let decoded = try JSONDecoder().decode(LocalTestReportBundle.self, from: wholeData)
        XCTAssertEqual(decoded.userProvidedObservations.physical.videoApp, physical.videoApp)
        XCTAssertEqual(decoded.userProvidedObservations.physical.adapterTV, physical.adapterTV)
    }

    func testLiteralAutomaticBundleTextAndBothSharePayloadBytesAreFrozen() throws {
        let snapshot = HIDConnectionSnapshotV1.testSnapshot()
        let history = [
            HIDDiagnosticEntry(
                sequence: 2, elapsedDeciseconds: 1, connectionEpoch: 1, databaseGeneration: 1,
                label: .staleWorkDropped, role: .reportMouse, managerState: .poweredOn,
                protocolMode: .report, semantic: .motion, isActive: true, count: 7
            ),
            HIDDiagnosticEntry(
                sequence: 1, elapsedDeciseconds: 0, connectionEpoch: 1, databaseGeneration: 1,
                label: .controllerStarted, role: nil, managerState: nil,
                protocolMode: nil, semantic: nil, isActive: nil, count: nil
            )
        ]
        let automatic = AutomaticDiagnosticReportV1(
            appVersion: "1.0", buildNumber: "3", controllerClass: .iphone,
            controllerOS: .init(major: 26, minor: 4, patch: 1), snapshot: snapshot, history: history
        )
        let automaticJSON = #"{"appVersion":"1.0","buildNumber":"3","controllerClass":"iphone","controllerOS":{"major":26,"minor":4,"patch":1},"history":[{"connectionEpoch":1,"databaseGeneration":1,"elapsedDeciseconds":0,"label":"controllerStarted","sequence":1},{"connectionEpoch":1,"count":7,"databaseGeneration":1,"elapsedDeciseconds":1,"isActive":true,"label":"staleWorkDropped","managerState":"poweredOn","protocolMode":"report","role":"reportMouse","semantic":"motion","sequence":2}],"schemaVersion":1,"snapshot":{"acceptsUserInput":false,"activeSubscribedRoles":[],"anonymousCentralCount":0,"baselinePendingRoles":[],"capabilities":[],"connectionEpoch":1,"databaseGeneration":1,"databaseOrigin":"installed","databasePhase":"ready","hasActiveCentral":false,"isAdvertising":true,"managerState":"poweredOn","protocolMode":"report","schemaVersion":1,"sequence":1,"targetControl":"active"}}"#
        XCTAssertEqual(String(decoding: try automatic.canonicalJSONData(), as: UTF8.self), automaticJSON)

        let physical = PhysicalTestReportV1(
            controllerClass: .iphone,
            controllerOS: .init(major: 26, minor: 4, patch: 1)
        )
        let compatibility = Dictionary(
            uniqueKeysWithValues: CompatibilityCheck.allCases.map { ($0, CompatibilityResult.unverified) }
        )
        let bundle = LocalTestReportBundle(physical: physical, compatibility: compatibility, automatic: automatic)
        let physicalJSON = #"{"schemaVersion":1,"controllerClass":"iphone","controllerOS":{"major":26,"minor":4,"patch":1},"targetClass":"unknown","targetOS":{"kind":"unknown"},"accountCorrelation":"unknown","association":"unknown","connect":"unknown","reconnect":"unknown","interruptionRecovery":"unknown","videoLaunch":"unknown","playback":"unknown","sleepWake":"unknown","videoApp":"","adapterTV":""}"#
        let compatibilityJSON = #"[{"check":"pointer","result":"unverified"},{"check":"click","result":"unverified"},{"check":"drag","result":"unverified"},{"check":"scroll","result":"unverified"},{"check":"back","result":"unverified"},{"check":"home","result":"unverified"},{"check":"playPause","result":"unverified"}]"#
        let bundleJSON = "{\"schemaVersion\":1,\"userProvidedObservations\":{\"physical\":\(physicalJSON),\"compatibility\":\(compatibilityJSON)},\"automaticDiagnostics\":\(automaticJSON)}"
        let text = """
        DRIFT REMOTE TEST REPORT

        USER-PROVIDED OBSERVATIONS
        \(physicalJSON)

        COMPATIBILITY RESULTS
        pointer: unverified
        click: unverified
        drag: unverified
        scroll: unverified
        back: unverified
        home: unverified
        playPause: unverified

        AUTOMATIC DIAGNOSTICS
        \(automaticJSON)
        """
        let expectedJSONData = Data(bundleJSON.utf8)
        let expectedTextData = Data(text.utf8)

        XCTAssertEqual(try bundle.jsonData(), expectedJSONData)
        XCTAssertEqual(try bundle.textData(), expectedTextData)
        XCTAssertEqual(
            try bundle.shareItem(format: .json),
            LocalReportShareItem(filename: "Drift-Remote-Test-Report.json", data: expectedJSONData)
        )
        XCTAssertEqual(
            try bundle.shareItem(format: .text),
            LocalReportShareItem(filename: "Drift-Remote-Test-Report.txt", data: expectedTextData)
        )
    }

    func testDiagnosticAccessibilitySummaryDescribesReadyConnectedInputWithoutRawJSON() {
        let report = AutomaticDiagnosticReportV1(
            appVersion: "1.0",
            buildNumber: "3",
            controllerClass: .iphone,
            controllerOS: .init(major: 26, minor: 4, patch: 1),
            snapshot: .testSnapshot(
                hasActiveCentral: true,
                activeSubscribedRoles: [.reportMouse],
                capabilities: [.pointer],
                acceptsUserInput: true
            ),
            history: []
        )

        XCTAssertEqual(
            report.accessibilitySummary,
            "Bluetooth on. Remote service ready. Target connected. Input available. No recent diagnostic events."
        )
        XCTAssertFalse(report.accessibilitySummary.contains("{"))
        XCTAssertFalse(report.accessibilitySummary.contains("schemaVersion"))
    }

    func testDiagnosticAccessibilitySummaryMapsEveryBluetoothAndServiceState() {
        let managerExpectations: [(HIDManagerState, String)] = [
            (.unknown, "Bluetooth status unknown."),
            (.resetting, "Bluetooth restarting."),
            (.unsupported, "Bluetooth unsupported."),
            (.unauthorized, "Bluetooth access not allowed."),
            (.poweredOff, "Bluetooth off."),
            (.poweredOn, "Bluetooth on.")
        ]
        for (managerState, expected) in managerExpectations {
            XCTAssertTrue(
                diagnosticReport(managerState: managerState).accessibilitySummary.hasPrefix(expected),
                "Missing spoken mapping for \(managerState)"
            )
        }

        let phaseExpectations: [(HIDDatabasePhase, String)] = [
            (.absent, "Remote service not installed."),
            (.installing, "Remote service setting up."),
            (.ready, "Remote service ready."),
            (.rejected, "Remote service unavailable.")
        ]
        for (databasePhase, expected) in phaseExpectations {
            XCTAssertTrue(
                diagnosticReport(databasePhase: databasePhase).accessibilitySummary.contains(expected),
                "Missing spoken mapping for \(databasePhase)"
            )
        }
    }

    func testDiagnosticAccessibilitySummaryDescribesPausedTargetAndPluralizedHistory() {
        let oneEvent = diagnosticEntry(sequence: 1)
        let twoEvents = [oneEvent, diagnosticEntry(sequence: 2)]

        XCTAssertTrue(diagnosticReport(history: [oneEvent]).accessibilitySummary.hasSuffix("1 recent diagnostic event."))
        XCTAssertEqual(
            diagnosticReport(
                targetControl: .suspended,
                hasActiveCentral: true,
                acceptsUserInput: false,
                history: twoEvents
            ).accessibilitySummary,
            "Bluetooth on. Remote service ready. Target connected but paused. Input unavailable. 2 recent diagnostic events."
        )
        XCTAssertTrue(diagnosticReport().accessibilitySummary.contains("No target connected."))
    }

    private func diagnosticReport(
        managerState: HIDManagerState = .poweredOn,
        databasePhase: HIDDatabasePhase = .ready,
        targetControl: HIDTargetControl = .active,
        hasActiveCentral: Bool = false,
        acceptsUserInput: Bool = false,
        history: [HIDDiagnosticEntry] = []
    ) -> AutomaticDiagnosticReportV1 {
        AutomaticDiagnosticReportV1(
            appVersion: "1.0",
            buildNumber: "3",
            controllerClass: .iphone,
            controllerOS: .init(major: 26, minor: 4, patch: 1),
            snapshot: .testSnapshot(
                managerState: managerState,
                databasePhase: databasePhase,
                targetControl: targetControl,
                hasActiveCentral: hasActiveCentral,
                acceptsUserInput: acceptsUserInput
            ),
            history: history
        )
    }

    private func diagnosticEntry(sequence: UInt64) -> HIDDiagnosticEntry {
        HIDDiagnosticEntry(
            sequence: sequence,
            elapsedDeciseconds: UInt32(sequence),
            connectionEpoch: 1,
            databaseGeneration: 1,
            label: .managerChanged,
            role: nil,
            managerState: .poweredOn,
            protocolMode: nil,
            semantic: nil,
            isActive: nil,
            count: nil
        )
    }
}
