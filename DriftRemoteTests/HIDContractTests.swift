import XCTest
@testable import DriftRemote

final class HIDContractTests: XCTestCase {
    func testCanonicalUUIDsAndStaticMetadata() {
        XCTAssertEqual(HIDContract.hidServiceUUID, "00001812-0000-1000-8000-00805F9B34FB")
        XCTAssertEqual(HIDContract.batteryServiceUUID, "0000180F-0000-1000-8000-00805F9B34FB")
        XCTAssertTrue(HIDContract.allUUIDStrings.allSatisfy { $0.count == 36 })
        XCTAssertEqual(HIDContract.hidInformation, Data([0x11, 0x01, 0x00, 0x02]))
        XCTAssertEqual(HIDContract.reportMap.count, 171)
        XCTAssertEqual(HIDContract.advertisedName, "Drift Remote")
    }

    func testNormativeReportPayloads() {
        XCTAssertEqual(HIDReport.mouseNeutral.data, Data([0, 0, 0, 0]))
        XCTAssertEqual(HIDReport.primaryClick.data, Data([1, 0, 0, 0]))
        XCTAssertEqual(HIDReport.mouseReport(buttons: 1, x: -3, y: 4).data, Data([1, 0xFD, 4, 0]))
        XCTAssertEqual(HIDReport.consumerNeutral.data, Data([0, 0]))
        XCTAssertEqual(HIDReport.bootMouseReport(buttons: 1, x: -3, y: 4).data, Data([1, 0xFD, 4]))
    }

    func testMouseMotionUsesTwosComplement() {
        XCTAssertEqual(HIDReport.mouse(x: -127, y: 127).data, Data([0, 0x81, 0x7F, 0]))
    }

    func testReportMouseCarriesSignedWheelWithoutPointerOrButtonMovement() {
        XCTAssertEqual(
            HIDReport.mouseReport(buttons: 0, x: 0, y: 0, wheel: 8).data,
            Data([0, 0, 0, 8])
        )
        XCTAssertEqual(
            HIDReport.mouseReport(buttons: 0, x: 0, y: 0, wheel: -8).data,
            Data([0, 0, 0, 0xF8])
        )
        XCTAssertEqual(
            HIDReport.mouseReport(buttons: 7, x: -127, y: 127, wheel: -127).data,
            Data([7, 0x81, 0x7F, 0x81])
        )
    }

    func testPointerDragAndBootMousePayloadsRemainWheelFree() {
        XCTAssertEqual(HIDReport.mouse(x: 2, y: -3).data, Data([0, 2, 0xFD, 0]))
        XCTAssertEqual(HIDReport.mouseReport(buttons: 1, x: 2, y: -3).data, Data([1, 2, 0xFD, 0]))
        XCTAssertEqual(HIDReport.bootMouseReport(buttons: 0, x: 2, y: -3).data, Data([0, 2, 0xFD]))
    }

    /// The codes Apple's Accessory Design Guidelines (R32, tables 14-1 to 14-3) list for keyboards.
    func testEveryKeySendsAppleDocumentedCode() {
        let codes: [RemoteKey: Data] = [
            .back: Data([0, 0, 0x29, 0, 0, 0, 0, 0]),
            .home: Data([0x40, 0]),
            .playPause: Data([0xCD, 0]),
            .volumeDown: Data([0xEA, 0]),
            .volumeUp: Data([0xE9, 0]),
            .screenOff: Data([0x30, 0]),
            .showKeyboard: Data([0xAE, 0x01]),
        ]
        for key in RemoteKey.allCases {
            XCTAssertEqual(key.press.data, codes[key], key.rawValue)
            XCTAssertTrue(key.press.neutral.allSatisfy { $0 == 0 }, key.rawValue)
            XCTAssertEqual(key.press.neutral.count, key.press.data.count, key.rawValue)
        }
    }
}
