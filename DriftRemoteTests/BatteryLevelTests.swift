import XCTest
@testable import DriftRemote

final class BatteryLevelTests: XCTestCase {
    func testBatteryMapping() {
        XCTAssertEqual(BatteryLevel.byte(from: -1), 100)
        XCTAssertEqual(BatteryLevel.byte(from: .nan), 100)
        XCTAssertEqual(BatteryLevel.byte(from: .infinity), 100)
        XCTAssertEqual(BatteryLevel.byte(from: 0.504), 50)
        XCTAssertEqual(BatteryLevel.byte(from: 0.505), 51)
        XCTAssertEqual(BatteryLevel.byte(from: 1.5), 100)
    }
}
