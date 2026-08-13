import XCTest

@MainActor
final class RemoteUITests: XCTestCase {
    private func launch(_ fixture: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-drift-fixture", fixture, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    func testConnectedRemoteHasTrackpadAndControls() {
        let app = launch("connected")
        XCTAssertEqual(app.staticTexts["remote.status.title"].label, "Connected")
        XCTAssertTrue(app.descendants(matching: .any)["remote.trackpad"].exists)
        XCTAssertTrue(app.buttons["remote.control.back"].exists)
        XCTAssertTrue(app.buttons["remote.control.home"].exists)
        XCTAssertTrue(app.buttons["remote.control.playPause"].exists)
    }

    func testPermissionPrimerContinues() {
        let app = launch("permissionPrimer")
        XCTAssertTrue(app.buttons["permission.continue"].waitForExistence(timeout: 2))
        app.buttons["permission.continue"].tap()
        XCTAssertEqual(app.staticTexts["remote.status.title"].label, "Preparing remote")
    }

    func testCapabilityAccessibilityValues() {
        let app = launch("connectedMouseOnly")
        XCTAssertEqual(app.buttons["remote.control.back"].value as? String, "Not available from this device")
        XCTAssertEqual(app.buttons["remote.control.playPause"].value as? String, "Not available from this device")
    }

    func testBootModeExplainsPlayPause() {
        let app = launch("connectedBoot")
        XCTAssertEqual(app.buttons["remote.control.playPause"].value as? String, "Not available in Boot Mode")
    }

    func testPairingHelpFixture() {
        let app = launch("pairingHelp")
        XCTAssertTrue(app.navigationBars["Pair another device"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.segmentedControls["pairing.target"].exists)
    }

    func testCompatibilityHasIndependentHomeAndDragRows() {
        let app = launch("compatibilityMixed")
        XCTAssertTrue(app.buttons["compatibility.home.passed"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["compatibility.drag.passed"].exists)
        XCTAssertEqual(app.buttons["compatibility.home.passed"].label, "Mark Home as worked")
        XCTAssertEqual(app.buttons["compatibility.drag.passed"].label, "Mark Drag as worked")
    }

    func testConnectedLandscapeLayout() {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }

        let app = launch("connected")
        XCTAssertTrue(app.descendants(matching: .any)["remote.trackpad"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["remote.control.back"].isHittable)
        XCTAssertTrue(app.buttons["remote.control.home"].isHittable)
        XCTAssertTrue(app.buttons["remote.control.playPause"].isHittable)

        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "landscape-connected"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
