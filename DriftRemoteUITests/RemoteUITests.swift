import XCTest

/// What a person does with each screen, on fixtures. Nothing here touches Bluetooth, so none of it says a button
/// works on another device: docs/testing.md lists what only two real devices can show.
@MainActor
final class RemoteUITests: XCTestCase {
    private func launch(_ fixture: String, extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-drift-fixture", fixture, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extraArguments
        app.launch()
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private let largest = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    private let buttons = ["back", "type", "home", "volumeDown", "playPause", "volumeUp"].map { "remote.control.\($0)" }

    // MARK: First time

    func testFirstLaunchLeadsToTheThreeSteps() {
        let app = launch("permissionPrimer")
        XCTAssertTrue(app.buttons["permission.continue"].waitForExistence(timeout: 5))
        app.buttons["permission.continue"].tap()
        XCTAssertTrue(app.staticTexts["Keep this open"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'AssistiveTouch'")).firstMatch.exists)
        app.buttons["iPhone"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any).containing(NSPredicate(format: "label CONTAINS 'AssistiveTouch'")).firstMatch.waitForExistence(timeout: 5),
                      "an iPhone needs AssistiveTouch on, so its steps say so")
        app.buttons["iPad"].firstMatch.tap()
    }

    func testLookingAgainKeepsTheRemoteAndOffersTheSteps() {
        let app = launch("lookingLonger")
        XCTAssertTrue(element(app, "remote.trackpad").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["remote.control.playPause"].exists)
        app.buttons["pad.steps"].tap()
        XCTAssertTrue(element(app, "help.content").waitForExistence(timeout: 5))
    }

    func testTappingTheNameStartsTheConnectionFromHere() {
        for screen in ["found", "foundAgain"] {
            let app = launch(screen)
            XCTAssertTrue(app.staticTexts["Tap your iPad"].waitForExistence(timeout: 5), screen)
            app.buttons["nearby.device"].firstMatch.tap()
            XCTAssertTrue(app.staticTexts["Connecting. Keep both awake."].waitForExistence(timeout: 5), screen)
        }
    }

    // MARK: The remote

    func testEveryButtonIsThereAndBigEnoughForAThumbInTheDark() {
        let app = launch("connected")
        XCTAssertTrue(element(app, "remote.trackpad").waitForExistence(timeout: 5))
        for button in buttons {
            let found = element(app, button)
            XCTAssertTrue(found.isHittable, button)
            XCTAssertGreaterThanOrEqual(found.frame.width, 59.5, button)
            XCTAssertGreaterThanOrEqual(found.frame.height, 59.5, button)
        }
    }

    func testTheLargestTextStillShowsEveryButton() {
        let app = launch("connected", extraArguments: largest)
        XCTAssertTrue(element(app, "remote.trackpad").waitForExistence(timeout: 5))
        for button in buttons + ["remote.sleep", "remote.more"] { XCTAssertTrue(element(app, button).isHittable, button) }
    }

    func testAButtonTheOtherDeviceCannotUseSaysSo() {
        let app = launch("connectedMouseOnly")
        XCTAssertTrue(app.buttons["remote.control.back"].waitForExistence(timeout: 5))
        for button in ["remote.control.back", "remote.control.playPause"] {
            XCTAssertEqual(app.buttons[button].value as? String, "Doesn’t work with this device")
        }
    }

    func testSleepAsksBeforeTurningOffTheScreen() {
        let app = launch("connected")
        app.buttons["remote.sleep"].tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Turn off iPad screen'")).firstMatch.waitForExistence(timeout: 5))
    }

    func testTheMenuOpensHelp() {
        let app = launch("connected")
        app.buttons["remote.more"].tap()
        app.buttons["Help"].tap()
        XCTAssertTrue(element(app, "help.content").waitForExistence(timeout: 5))
        app.buttons["Close Help"].tap()
        XCTAssertTrue(element(app, "remote.trackpad").waitForExistence(timeout: 5))
    }

    func testTheFirstTouchInTheNightOnlyWakesThePhone() {
        let app = launch("night")
        let cover = element(app, "night.cover")
        XCTAssertTrue(cover.waitForExistence(timeout: 5))
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        XCTAssertTrue(cover.waitForNonExistence(timeout: 5))
        XCTAssertEqual(element(app, "remote.trackpad.trace").value as? String, "", "the waking touch must not click anything on the iPad")
    }

    // MARK: Type

    func testTypingShowsTheLineAndReturnPutsItAway() {
        let app = launch("connected")
        app.buttons["remote.control.type"].tap()
        let line = element(app, "type.line")
        XCTAssertTrue(line.waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "remote.trackpad").exists, "the search box over there still has to be tapped")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        app.typeText("Moon 2")
        XCTAssertEqual(line.value as? String, "Moon 2")
        app.typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertEqual(line.value as? String, "Moon ")
        app.typeText("\n")
        XCTAssertTrue(line.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["remote.control.playPause"].waitForExistence(timeout: 5))
    }

    // MARK: Trackpad

    func testRealTrackpadGestureTracesHoldDragAndRelease() {
        let app = launch("connected")
        let trackpad = app.descendants(matching: .any)["remote.trackpad"]
        let trace = app.descendants(matching: .any)["remote.trackpad.trace"]
        XCTAssertTrue(trackpad.waitForExistence(timeout: 2))
        let start = trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.4))
        let end = trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.6))
        start.press(forDuration: 0.5, thenDragTo: end)
        XCTAssertTrue((trace.value as? String)?.contains("beginDrag|dragMotion|endDrag") == true)
    }

    func testRealTrackpadPrethresholdMotionRemainsTap() {
        let app = launch("connected")
        let trackpad = app.descendants(matching: .any)["remote.trackpad"]
        let trace = app.descendants(matching: .any)["remote.trackpad.trace"]
        XCTAssertTrue(trackpad.waitForExistence(timeout: 2))
        let start = trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = start.withOffset(CGVector(dx: 5, dy: 0))
        start.press(forDuration: 0.1, thenDragTo: end)
        XCTAssertTrue((trace.value as? String)?.contains("click") == true)
        XCTAssertFalse((trace.value as? String)?.contains("motion") == true)
    }

    func testRealTrackpadMovementRoutesPointerMotion() {
        let app = launch("connected")
        let trackpad = app.descendants(matching: .any)["remote.trackpad"]
        let trace = app.descendants(matching: .any)["remote.trackpad.trace"]
        XCTAssertTrue(trackpad.waitForExistence(timeout: 2))
        let start = trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5))
        let end = trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: end)
        XCTAssertTrue((trace.value as? String)?.contains("motion") == true)
    }

    func testRejectedTrackpadHoldIsConsumedWithoutClickOrRelease() {
        let app = launch("connected", extraArguments: ["-drift-reject-drag"])
        let trackpad = app.descendants(matching: .any)["remote.trackpad"]
        XCTAssertTrue(trackpad.waitForExistence(timeout: 2))
        trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.5)
        let value = app.descendants(matching: .any)["remote.trackpad.trace"].value as? String
        XCTAssertTrue(value?.contains("beginDrag|rejectedDrag") == true)
        XCTAssertFalse(value?.contains("click") == true)
        XCTAssertFalse(value?.contains("endDrag") == true)
    }

    func testActiveTrackpadHoldRunsRealCancellationPath() {
        let app = launch("connected", extraArguments: ["-drift-auto-cancel-active-drag"])
        let trackpad = app.descendants(matching: .any)["remote.trackpad"]
        XCTAssertTrue(trackpad.waitForExistence(timeout: 2))
        trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.7)
        let trace = app.descendants(matching: .any)["remote.trackpad.trace"]
        XCTAssertTrue((trace.value as? String)?.contains("beginDrag|endDrag|cancel") == true)
    }

    func testInjectedTwoTouchFixtureUsesProductionRouterAndTracesOnlyScroll() {
        let app = launch("connected", extraArguments: ["-drift-inject-two-touch-scroll"])
        let trace = app.descendants(matching: .any)["remote.trackpad.trace"]

        XCTAssertTrue(trace.waitForExistence(timeout: 2))
        let value = trace.value as? String
        XCTAssertTrue(value?.contains("scroll") == true)
        XCTAssertFalse(value?.contains("motion") == true)
        XCTAssertFalse(value?.contains("click") == true)
        XCTAssertFalse(value?.contains("beginDrag") == true)
    }

    func testConnectionEpochChangeCancelsTheLocalAcceptedDrag() {
        let app = launch("connected", extraArguments: ["-drift-auto-advance-interaction-epoch"])
        let trackpad = app.descendants(matching: .any)["remote.trackpad"]
        let trace = app.descendants(matching: .any)["remote.trackpad.trace"]

        XCTAssertTrue(trackpad.waitForExistence(timeout: 2))
        trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.7)
        XCTAssertTrue((trace.value as? String)?.contains("beginDrag|endDrag|epoch") == true)
    }

    func testSessionLossCancelsTheLocalAcceptedDragAndRejectsTheTerminalTouch() {
        let app = launch("connected", extraArguments: ["-drift-auto-disconnect-interaction"])
        let trackpad = app.descendants(matching: .any)["remote.trackpad"]
        let trace = app.descendants(matching: .any)["remote.trackpad.trace"]

        XCTAssertTrue(trackpad.waitForExistence(timeout: 2))
        trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.7)
        XCTAssertTrue((trace.value as? String)?.contains("beginDrag|endDrag|disconnect") == true)
    }

    func testIncompleteSpatialGestureCancelsAndNeverClicks() {
        let app = launch("connected", extraArguments: ["-drift-inject-incomplete-touch"])
        let trace = app.descendants(matching: .any)["remote.trackpad.trace"]

        XCTAssertTrue(trace.waitForExistence(timeout: 2))
        let value = trace.value as? String
        XCTAssertTrue(value?.contains("begin|cancel") == true)
        XCTAssertFalse(value?.contains("click") == true)
    }
}
