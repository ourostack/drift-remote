import OuroFeel
import OuroFeelCore
import XCTest

/// Ouro Feel over every screen, upright and on its side: no words and no control sit under the clock, a bar or a
/// floating button, and no words are cut off. .github/workflows/feel-phones.yml runs it on six iPhones, from the
/// largest to an SE; the iPhone Duo has its own tour (DuoTourUITests).
@MainActor
final class FeelUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

    func testTrees() {
        let app = XCUIApplication()
        app.launchArguments = ["-drift-fixture", "connected", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["remote.trackpad"].firstMatch.waitForExistence(timeout: 60))
        Thread.sleep(forTimeInterval: 3)
        saveTrees("remote", app, in: self)
    }

    func testAskingForBluetooth() { check("permissionPrimer") { $0.buttons["permission.continue"] } }
    func testConnecting() { check("readyToPair") { $0.staticTexts["setup.title"] } }
    func testChoosingTheDevice() { check("found") { $0.buttons["nearby.device"] } }
    func testNoAnswer() { check("noAnswer") { $0.buttons["nearby.device"] } }
    func testChoosingItAgain() { check("foundAgain") { $0.buttons["nearby.device"] } }
    func testTheRemote() { check("connected") { $0.descendants(matching: .any)["remote.trackpad"].firstMatch } }
    func testTheFirstConnection() { check("firstConnection") { $0.descendants(matching: .any)["remote.trackpad"].firstMatch } }
    func testLookingAgain() { check("lookingLonger") { $0.buttons["pad.steps"] } }
    func testTyping() { check("typing") { $0.descendants(matching: .any)["type.line"].firstMatch } }
    func testHelp() { check("help") { $0.descendants(matching: .any)["help.content"].firstMatch } }
    func testTheNight() { check("night") { $0.descendants(matching: .any)["night.cover"].firstMatch } }

    /// Opens the app on one screen and runs both checks upright and on its side, with a picture of each.
    private func check(_ screen: String, sign: (XCUIApplication) -> XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-drift-fixture", screen, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        defer { app.terminate() }
        guard sign(app).waitForExistence(timeout: 60) else {
            return XCTFail("\(screen) never came up, so it was not checked", file: file, line: line)
        }
        if screen == "typing" { app.putKeyboardTipAway() }
        for (turned, at) in [(UIDeviceOrientation.portrait, "upright"), (.landscapeLeft, "on its side")] {
            XCUIDevice.shared.orientation = turned
            RunLoop.current.run(until: Date().addingTimeInterval(2.5))
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "\(screen), \(at)"
            shot.lifetime = .keepAlways
            add(shot)
            // Turning a large iPhone on its side once opened Help beside the remote, unasked.
            if screen != "help" {
                XCTAssertFalse(app.buttons["Close Help"].exists, "\(screen), \(at): Help opened by itself", file: file, line: line)
            }
            let feel = OuroFeel(app)
            for (result, what) in [(feel.clearOfChrome(), "clear of the chrome"), (feel.wordsAreWhole(), "words whole")] {
                feel.record(result, name: "\(screen), \(at): \(what)")
                if !result.passed { XCTFail("\(screen), \(at), \(what):\n\(result.text)", file: file, line: line) }
                print("FEEL: \(screen), \(at), \(what) \(result.passed ? "passed" : "FAILED")")
            }
        }
    }
}

/// Throwaway: what accessibility reads on one calm screen, for counting how much it asks of somebody.
@MainActor private func saveTrees(_ name: String, _ app: XCUIApplication, in test: XCTestCase) {
    print("[ouro-feel] probe only: saving trees")
    var last = ""
    for look in 0...8 {
        let now = app.debugDescription
        if now == last { return }
        last = now
        print("<<<TREE \(name)-\(look)\n\(now)\nTREE>>>")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "tree-\(name)-\(look)"
        shot.lifetime = .keepAlways
        test.add(shot)
        app.swipeUp(velocity: .slow)
        Thread.sleep(forTimeInterval: 1)
    }
}
