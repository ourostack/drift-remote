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

    /// How long to wait for something the app is about to do. A wait ends as soon as it happens, so this costs time only
    /// when a test fails. On a GitHub Mac at half speed, 5 s ran out just before the right answer came (drift-remote#47).
    private let patience: TimeInterval = 30

    /// How long a finger rests on the pad to start a drag. A drag starts after 0.4 s and the fixtures cut one off
    /// 0.1 s later. A busy simulator runs both late, and a finger that has already lifted leaves nothing to cut off.
    private let longHold: TimeInterval = 2

    /// Waits for the pad to have traced `events`, one after another.
    private func assertTraced(_ app: XCUIApplication, _ events: String, file: StaticString = #filePath, line: UInt = #line) {
        let trace = element(app, "remote.trackpad.trace")
        let traced = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", events), object: trace)
        let result = XCTWaiter().wait(for: [traced], timeout: patience)
        XCTAssertEqual(result, .completed, "the pad traced \(String(describing: trace.value)), not \(events)", file: file, line: line)
    }

    /// Waits for the line to read `text`. It's redrawn after each letter is sent, so one look can come too soon.
    private func assertReads(_ line: XCUIElement, _ text: String, file: StaticString = #filePath, at: UInt = #line) {
        let reads = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: line)
        let result = XCTWaiter().wait(for: [reads], timeout: patience)
        XCTAssertEqual(result, .completed, "the line reads \(String(describing: line.value)), not \(text)", file: file, line: at)
    }

    /// Slides a finger until the pad has traced `event`. The app tells a tap (up within 0.35 s) and a slide (off within
    /// 0.4 s) from a hold by the clock, and a busy simulator can stretch either into a hold, so one try proves nothing.
    private func slide(_ app: XCUIApplication, from start: XCUICoordinate, to end: XCUICoordinate, untilTraced event: String,
                       file: StaticString = #filePath, line: UInt = #line) {
        let trace = element(app, "remote.trackpad.trace")
        let traced = NSPredicate(format: "value CONTAINS %@", event)
        for _ in 1...5 {
            start.press(forDuration: 0.05, thenDragTo: end)
            if XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: traced, object: trace)], timeout: 5) == .completed { return }
        }
        XCTFail("the pad traced \(String(describing: trace.value)), not \(event), in five tries", file: file, line: line)
    }

    /// Holds a finger on the pad, and drags it to `end` if given, until the pad has traced `events`. A stalled simulator
    /// can deliver the whole press at once, with the finger already up when the hold is due, so one try proves nothing.
    private func hold(_ app: XCUIApplication, at start: XCUICoordinate, dragTo end: XCUICoordinate? = nil, untilTraced events: String,
                      file: StaticString = #filePath, line: UInt = #line) {
        let trace = element(app, "remote.trackpad.trace")
        let traced = NSPredicate(format: "value CONTAINS %@", events)
        for _ in 1...3 {
            if let end { start.press(forDuration: longHold, thenDragTo: end) } else { start.press(forDuration: longHold) }
            if XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: traced, object: trace)], timeout: 10) == .completed { return }
        }
        XCTFail("the pad traced \(String(describing: trace.value)), not \(events), in three tries", file: file, line: line)
    }

    // MARK: First time

    func testFirstLaunchLeadsToTheThreeSteps() {
        let app = launch("permissionPrimer")
        XCTAssertTrue(app.buttons["permission.continue"].waitForExistence(timeout: patience))
        app.buttons["permission.continue"].tap()
        XCTAssertTrue(app.staticTexts["Keep this open"].waitForExistence(timeout: patience))
        XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'AssistiveTouch'")).firstMatch.exists)
        app.buttons["iPhone"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any).containing(NSPredicate(format: "label CONTAINS 'AssistiveTouch'")).firstMatch.waitForExistence(timeout: patience),
                      "an iPhone needs AssistiveTouch on, so its steps say so")
        app.buttons["iPad"].firstMatch.tap()
    }

    func testLookingAgainKeepsTheRemoteAndOffersTheSteps() {
        let app = launch("lookingLonger")
        XCTAssertTrue(element(app, "remote.trackpad").waitForExistence(timeout: patience))
        XCTAssertTrue(app.buttons["remote.control.playPause"].exists)
        app.buttons["pad.steps"].tap()
        XCTAssertTrue(element(app, "help.content").waitForExistence(timeout: patience))
    }

    func testTappingTheNameStartsTheConnectionFromHere() {
        for screen in ["found", "foundAgain"] {
            let app = launch(screen)
            XCTAssertTrue(app.staticTexts["Tap your iPad"].waitForExistence(timeout: patience), screen)
            app.buttons["nearby.device"].firstMatch.tap()
            XCTAssertTrue(app.staticTexts["Keep both awake."].waitForExistence(timeout: patience), screen)
        }
    }

    // MARK: The remote

    func testEveryButtonIsThereAndBigEnoughForAThumbInTheDark() {
        let app = launch("connected")
        XCTAssertTrue(element(app, "remote.trackpad").waitForExistence(timeout: patience))
        for button in buttons {
            let found = element(app, button)
            XCTAssertTrue(found.isHittable, button)
            XCTAssertGreaterThanOrEqual(found.frame.width, 59.5, button)
            XCTAssertGreaterThanOrEqual(found.frame.height, 59.5, button)
        }
    }

    func testTheLargestTextStillShowsEveryButton() {
        let app = launch("connected", extraArguments: largest)
        XCTAssertTrue(element(app, "remote.trackpad").waitForExistence(timeout: patience))
        for button in buttons + ["remote.sleep", "remote.more"] { XCTAssertTrue(element(app, button).isHittable, button) }
    }

    func testAButtonTheOtherDeviceCannotUseSaysSo() {
        let app = launch("connectedMouseOnly")
        XCTAssertTrue(app.buttons["remote.control.back"].waitForExistence(timeout: patience))
        for button in ["remote.control.back", "remote.control.playPause"] {
            XCTAssertEqual(app.buttons[button].value as? String, "Doesn’t work with this device")
        }
    }

    func testSleepAsksBeforeTurningOffTheScreen() {
        let app = launch("connected")
        app.buttons["remote.sleep"].tap()
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS 'Turn off iPad screen'")).firstMatch.waitForExistence(timeout: patience))
    }

    func testTheMenuOpensHelp() {
        let app = launch("connected")
        app.buttons["remote.more"].tap()
        app.buttons["Help"].tap()
        XCTAssertTrue(element(app, "help.content").waitForExistence(timeout: patience))
        app.buttons["Close Help"].tap()
        XCTAssertTrue(element(app, "remote.trackpad").waitForExistence(timeout: patience))
    }

    func testAnIdeaIsSentFromHelp() {
        let app = launch("connected")
        app.buttons["remote.more"].tap()
        app.buttons["Help"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Got an idea?'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: patience))
        row.tap()
        let paper = app.ideasPaper
        XCTAssertTrue(paper.waitForExistence(timeout: patience), "there's nothing to write on")
        paper.tap()
        paper.typeText("a night light")
        let send = app.buttons["Send"].firstMatch
        for _ in 0..<5 where !send.isHittable { app.swipeUp() }
        send.tap()
        XCTAssertTrue(app.staticTexts["Yours"].waitForExistence(timeout: patience), "it isn't under Yours")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(paper.waitForNonExistence(timeout: patience))
        XCTAssertTrue(element(app, "help.content").exists, "closing the ideas should go back to Help")
    }

    /// Whoever opens Help before connecting is stuck on that, so it comes first, and the idea right after.
    func testHelpBeforeConnectingStartsWithConnecting() {
        let app = launch("readyToPair")
        app.buttons["setup.help"].tap()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Got an idea?'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: patience))
        XCTAssertLessThan(app.staticTexts["Connect"].firstMatch.frame.minY, row.frame.minY)
        XCTAssertLessThan(row.frame.minY, app.staticTexts["On the trackpad"].firstMatch.frame.minY)
    }

    func testTheFirstTouchInTheNightOnlyWakesThePhone() {
        let app = launch("night")
        let cover = element(app, "night.cover")
        XCTAssertTrue(cover.waitForExistence(timeout: patience))
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        XCTAssertTrue(cover.waitForNonExistence(timeout: patience))
        XCTAssertEqual(element(app, "remote.trackpad.trace").value as? String, "", "the waking touch must not click anything on the iPad")
    }

    // MARK: Type

    func testTypingShowsTheLineAndReturnPutsItAway() {
        let app = launch("connected")
        app.buttons["remote.control.type"].tap()
        let line = element(app, "type.line")
        XCTAssertTrue(line.waitForExistence(timeout: patience))
        XCTAssertTrue(element(app, "remote.trackpad").exists, "the search box over there still has to be tapped")
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: patience))
        app.typeText("Moon 2")
        assertReads(line, "Moon 2")
        app.typeText(XCUIKeyboardKey.delete.rawValue)
        assertReads(line, "Moon ")
        app.typeText("\n")
        XCTAssertTrue(line.waitForNonExistence(timeout: patience))
        XCTAssertTrue(app.buttons["remote.control.playPause"].waitForExistence(timeout: patience))
    }

    // MARK: Trackpad

    func testRealTrackpadGestureTracesHoldDragAndRelease() {
        let app = launch("connected")
        let trackpad = app.descendants(matching: .any)["remote.trackpad"]
        XCTAssertTrue(trackpad.waitForExistence(timeout: patience))
        let start = trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.4))
        let end = trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.6))
        hold(app, at: start, dragTo: end, untilTraced: "beginDrag|dragMotion|endDrag")
    }

    func testRealTrackpadPrethresholdMotionRemainsTap() {
        let app = launch("connected")
        let trackpad = app.descendants(matching: .any)["remote.trackpad"]
        let trace = app.descendants(matching: .any)["remote.trackpad.trace"]
        XCTAssertTrue(trackpad.waitForExistence(timeout: patience))
        let start = trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = start.withOffset(CGVector(dx: 5, dy: 0))
        slide(app, from: start, to: end, untilTraced: "click")
        XCTAssertFalse((trace.value as? String)?.contains("motion") == true)
    }

    func testRealTrackpadMovementRoutesPointerMotion() {
        let app = launch("connected")
        let trackpad = app.descendants(matching: .any)["remote.trackpad"]
        XCTAssertTrue(trackpad.waitForExistence(timeout: patience))
        let start = trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5))
        let end = trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5))
        slide(app, from: start, to: end, untilTraced: "motion")
    }

    func testRejectedTrackpadHoldIsConsumedWithoutClickOrRelease() {
        let app = launch("connected", extraArguments: ["-drift-reject-drag"])
        let trackpad = app.descendants(matching: .any)["remote.trackpad"]
        XCTAssertTrue(trackpad.waitForExistence(timeout: patience))
        hold(app, at: trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), untilTraced: "beginDrag|rejectedDrag")
        let value = element(app, "remote.trackpad.trace").value as? String
        XCTAssertFalse(value?.contains("click") == true)
        XCTAssertFalse(value?.contains("endDrag") == true)
    }

    func testActiveTrackpadHoldRunsRealCancellationPath() {
        let app = launch("connected", extraArguments: ["-drift-auto-cancel-active-drag"])
        let trackpad = app.descendants(matching: .any)["remote.trackpad"]
        XCTAssertTrue(trackpad.waitForExistence(timeout: patience))
        hold(app, at: trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), untilTraced: "beginDrag|endDrag|cancel")
    }

    func testInjectedTwoTouchFixtureUsesProductionRouterAndTracesOnlyScroll() {
        let app = launch("connected", extraArguments: ["-drift-inject-two-touch-scroll"])
        let trace = app.descendants(matching: .any)["remote.trackpad.trace"]

        assertTraced(app, "scroll")
        let value = trace.value as? String
        XCTAssertFalse(value?.contains("motion") == true)
        XCTAssertFalse(value?.contains("click") == true)
        XCTAssertFalse(value?.contains("beginDrag") == true)
    }

    func testConnectionEpochChangeCancelsTheLocalAcceptedDrag() {
        let app = launch("connected", extraArguments: ["-drift-auto-advance-interaction-epoch"])
        let trackpad = app.descendants(matching: .any)["remote.trackpad"]

        XCTAssertTrue(trackpad.waitForExistence(timeout: patience))
        hold(app, at: trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), untilTraced: "beginDrag|endDrag|epoch")
    }

    func testSessionLossCancelsTheLocalAcceptedDragAndRejectsTheTerminalTouch() {
        let app = launch("connected", extraArguments: ["-drift-auto-disconnect-interaction"])
        let trackpad = app.descendants(matching: .any)["remote.trackpad"]

        XCTAssertTrue(trackpad.waitForExistence(timeout: patience))
        hold(app, at: trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), untilTraced: "beginDrag|endDrag|disconnect")
    }

    func testIncompleteSpatialGestureCancelsAndNeverClicks() {
        let app = launch("connected", extraArguments: ["-drift-inject-incomplete-touch"])
        let trace = app.descendants(matching: .any)["remote.trackpad.trace"]

        assertTraced(app, "begin|cancel")
        let value = trace.value as? String
        XCTAssertFalse(value?.contains("click") == true)
    }
}
