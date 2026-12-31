import OuroFeel
import OuroFeelCore
import XCTest
import notify

/// Ouro Feel over every screen, upright and on its side: every check Feel can make by looking at a screen (`look()`), so
/// a check it gains later runs here once project.yml takes that version. .github/workflows/feel-phones.yml runs it on
/// six iPhones, from the largest to an SE; the iPhone Duo has its own tour (DuoTourUITests).
@MainActor
final class FeelUITests: XCTestCase {
    override func setUp() { continueAfterFailure = true }

    override func tearDown() { XCUIDevice.shared.orientation = .portrait }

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
    func testTheIdeas() {
        check("help", named: "ideas", then: { $0.openIdeas() }) { $0.descendants(matching: .any)["help.content"].firstMatch }
    }
    func testTheNight() { check("night") { $0.descendants(matching: .any)["night.cover"].firstMatch } }

    /// Straight after launch: the first, and one that knows a device.
    func testNothingOpensUnasked() {
        for (screen, sign) in [("permissionPrimer", "permission.continue"), ("connected", "remote.trackpad")] {
            let app = launch(screen)
            XCTContext.runActivity(named: screen) { _ in
                let feel = OuroFeel(app)
                feel.expect(feel.nothingOpensUnasked())
                XCTAssertTrue(app.descendants(matching: .any)[sign].firstMatch.waitForExistence(timeout: 60), "\(screen) never came up, so it was not checked")
            }
            app.terminate()
        }
    }

    /// Before Bluetooth has answered, on a first launch and on one that remembers a device.
    func testItSaysOnlyWhatItKnows() {
        for (screen, title, then, when) in [("preparing", "setup.title", "found", "a first launch"), ("looking", "pad.title", "connected", "a remembered device")] {
            let app = launch(screen, also: ["-drift-fixture-then", then])
            let found = app.descendants(matching: .any)["nearby.device"].firstMatch, looking = app.descendants(matching: .any)[title].firstMatch
            XCTAssertTrue(looking.waitForExistence(timeout: 60), "\(when) never came up, so it was not checked")
            let feel = OuroFeel(app)
            let known = feel.record(feel.saysOnlyWhatItKnows(when: when) {
                notify_post("bot.ouro.drift.fixture-then")
                // The trackpad is there before the answer too, so a connection shows by what it takes away.
                return then == "connected" ? looking.waitForNonExistence(timeout: 30) : found.waitForExistence(timeout: 30)
            }, name: "says only what it knows, \(when)")
            // Whoever reads the report judges what it finds, but it has to have looked.
            XCTAssertFalse(known.findings.contains(where: \.unchecked), known.text)
            print("FEEL: \(when), says only what it knows: \(known.text)")
            app.terminate()
        }
    }

    private func launch(_ screen: String, also: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-drift-fixture", screen, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + also
        app.launch()
        return app
    }

    /// Done, pressed while the keyboard is still coming up: the trackpad goes back from where it is.
    func testChangingYourMindAboutTyping() {
        let app = XCUIApplication()
        app.launchArguments = ["-drift-fixture", "connected", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment = OuroFeel.injectedRecorderEnvironment ?? [:]
        app.launch()
        let type = app.buttons["remote.control.type"]
        XCTAssertTrue(type.waitForExistence(timeout: 60), "the remote never came up, so it was not checked")
        let feel = OuroFeel(app)
        feel.expect(feel.keepsMoving("remote.trackpad", whenPressing: "type.done") { type.tap() })
    }

    /// Opens the app on one screen and looks at it upright and on its side, with a picture of each.
    /// `then` opens what is shown over the screen a fixture starts with, and `named` is what to call it.
    private func check(_ fixture: String, named: String? = nil, then: (XCUIApplication) -> Void = { _ in }, sign: (XCUIApplication) -> XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let screen = named ?? fixture
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-drift-fixture", fixture, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        defer { app.terminate() }
        var drawn = false
        for launch in 1...2 where !drawn {
            app.launch()
            guard sign(app).waitForExistence(timeout: 60) else {
                return XCTFail("\(screen) never came up, so it was not checked", file: file, line: line)
            }
            drawn = isDrawn()
            if !drawn {
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                shot.name = "\(screen), black on launch \(launch)"
                shot.lifetime = .keepAlways
                add(shot)
                print("FEEL: \(screen) stayed black on launch \(launch)")
            }
        }
        guard drawn else {
            return XCTFail("\(screen) stayed black on two launches, so it was not checked", file: file, line: line)
        }
        if screen == "typing" { app.putKeyboardTipAway() }
        then(app)
        for (turned, at) in [(UIDeviceOrientation.portrait, "upright"), (.landscapeLeft, "on its side")] {
            XCUIDevice.shared.orientation = turned
            RunLoop.current.run(until: Date().addingTimeInterval(2.5))
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "\(screen), \(at)"
            shot.lifetime = .keepAlways
            add(shot)
            // Turning a large iPhone on its side once opened Help beside the remote, unasked.
            if fixture != "help" {
                XCTAssertFalse(app.buttons["Close Help"].exists, "\(screen), \(at): Help opened by itself", file: file, line: line)
            }
            let feel = OuroFeel(app)
            for result in feel.look() {
                feel.record(result, name: "\(screen), \(at): \(result.check)")
                if !result.passed { XCTFail("\(screen), \(at), \(result.check):\n\(result.text)", file: file, line: line) }
                print("FEEL: \(screen), \(at), \(result.check) \(result.passed ? "passed" : "FAILED")")
            }
        }
        // screens.yml asks this of the largest iPhone and the SE only: iOS picks the clock's colour from what the app
        // paints behind it, which is the same on the four sizes between (drift-remote#44). Every other run asks.
        guard ProcessInfo.processInfo.environment["FEEL_CLOCK"] != "0" else {
            return print("FEEL: \(screen), upright, clock not asked of this phone")
        }
        // Upright, where the clock always shows. Last, since it scrolls the screen. Only Help is longer than one drag.
        XCUIDevice.shared.orientation = .portrait
        RunLoop.current.run(until: Date().addingTimeInterval(2.5))
        let feel = OuroFeel(app), clock = feel.clockStaysReadable(swipes: screen == "help" ? 3 : 1)
        feel.record(clock, name: "\(screen), upright: clock readable")
        if !clock.passed { XCTFail("\(screen), upright, clock readable:\n\(clock.text)", file: file, line: line) }
        print("FEEL: \(screen), upright, clock readable \(clock.passed ? "passed" : "FAILED")")
    }

    /// Whether the app has drawn anything within ten seconds. On a slow GitHub Mac an app can launch, and name every
    /// button to accessibility, while its screen stays black (drift-remote#47). The checks then read the clock and pass.
    private func isDrawn() -> Bool {
        for _ in 1...10 {
            if hasLight(XCUIScreen.main.screenshot().image.cgImage) { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        }
        return false
    }

    /// Whether any part of an upright picture of the screen, between the status bar and the home bar, is not black.
    private func hasLight(_ picture: CGImage?) -> Bool {
        let width = 200, height = 400
        guard let picture,
              let small = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
        small.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let grey = small.data?.assumingMemoryBound(to: UInt8.self) else { return false }
        // The clock and the island are in the top eighth, and the home bar in the bottom twentieth.
        return (width * height / 8..<width * height * 19 / 20).contains { grey[$0] > 8 }
    }
}
