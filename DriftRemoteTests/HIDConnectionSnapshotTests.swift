import Foundation
import XCTest
@testable import DriftRemote

final class HIDConnectionSnapshotTests: XCTestCase {
    func testSchemaHasOnlyAnonymousReadinessFieldsAndCanonicalJSON() throws {
        let snapshot = HIDConnectionSnapshotV1(
            sequence: 7,
            connectionEpoch: 11,
            databaseGeneration: 5,
            managerState: .poweredOn,
            databasePhase: .ready,
            databaseOrigin: .restored,
            protocolMode: .report,
            targetControl: .active,
            isAdvertising: true,
            anonymousCentralCount: 2,
            hasActiveCentral: true,
            activeSubscribedRoles: [.consumer, .reportMouse, .battery, .reportKeyboard],
            baselinePendingRoles: [.consumer, .reportKeyboard],
            capabilities: [.home, .pointer, .scroll],
            acceptsUserInput: false
        )

        XCTAssertEqual(snapshot.schemaVersion, 1)
        XCTAssertEqual(snapshot.activeSubscribedRoles, [.reportMouse, .reportKeyboard, .consumer, .battery])
        XCTAssertEqual(snapshot.baselinePendingRoles, [.reportKeyboard, .consumer])
        XCTAssertEqual(snapshot.capabilities, [.pointer, .scroll, .home])
        XCTAssertEqual(
            Set(Mirror(reflecting: snapshot).children.compactMap(\.label)),
            [
                "schemaVersion", "sequence", "connectionEpoch", "databaseGeneration",
                "managerState", "databasePhase", "databaseOrigin", "protocolMode",
                "targetControl", "isAdvertising", "anonymousCentralCount",
                "hasActiveCentral", "activeSubscribedRoles", "baselinePendingRoles",
                "capabilities", "acceptsUserInput"
            ]
        )

        let expected = #"{"acceptsUserInput":false,"activeSubscribedRoles":["reportMouse","reportKeyboard","consumer","battery"],"anonymousCentralCount":2,"baselinePendingRoles":["reportKeyboard","consumer"],"capabilities":["pointer","scroll","home"],"connectionEpoch":11,"databaseGeneration":5,"databaseOrigin":"restored","databasePhase":"ready","hasActiveCentral":true,"isAdvertising":true,"managerState":"poweredOn","protocolMode":"report","schemaVersion":1,"sequence":7,"targetControl":"active"}"#
        let data = try snapshot.canonicalJSONData()
        XCTAssertEqual(String(decoding: data, as: UTF8.self), expected)
        XCTAssertEqual(try JSONDecoder().decode(HIDConnectionSnapshotV1.self, from: data), snapshot)

        let forbidden = ["uuid", "identifier", "device", "account", "timestamp", "payload", "queue", "button"]
        let lowercased = expected.lowercased()
        XCTAssertTrue(forbidden.allSatisfy { !lowercased.contains($0) })
    }

    func testPublicEnumRawValuesAndSortOrdersAreFrozen() {
        XCTAssertEqual(HIDManagerState.allCases.map(\.rawValue), ["unknown", "resetting", "unsupported", "unauthorized", "poweredOff", "poweredOn"])
        XCTAssertEqual(HIDDatabasePhase.allCases.map(\.rawValue), ["absent", "installing", "ready", "rejected"])
        XCTAssertEqual(HIDDatabaseOrigin.allCases.map(\.rawValue), ["none", "installed", "restored"])
        XCTAssertEqual(HIDTargetControl.allCases.map(\.rawValue), ["active", "suspended"])
        XCTAssertEqual(HIDProtocolMode.allCases.map(\.rawValue), ["report", "boot"])
        XCTAssertEqual(HIDReportRole.allCases.map(\.rawValue), ["reportMouse", "bootMouse", "reportKeyboard", "bootKeyboard", "consumer", "battery"])
        XCTAssertEqual(RemoteCapability.allCases.map(\.rawValue), ["pointer", "click", "drag", "scroll", "back", "type", "home", "playPause", "volume", "screenOff", "showKeyboard"])
    }

    func testEqualityIncludesPublicationSequence() {
        let first = HIDConnectionSnapshotV1.disconnected(sequence: 1)
        let second = HIDConnectionSnapshotV1.disconnected(sequence: 2)
        XCTAssertNotEqual(first, second)
    }
}

private extension HIDConnectionSnapshotV1 {
    static func disconnected(sequence: UInt64) -> HIDConnectionSnapshotV1 {
        HIDConnectionSnapshotV1(
            sequence: sequence,
            connectionEpoch: 0,
            databaseGeneration: 0,
            managerState: .unknown,
            databasePhase: .absent,
            databaseOrigin: .none,
            protocolMode: .report,
            targetControl: .active,
            isAdvertising: false,
            anonymousCentralCount: 0,
            hasActiveCentral: false,
            activeSubscribedRoles: [],
            baselinePendingRoles: [],
            capabilities: [],
            acceptsUserInput: false
        )
    }
}
