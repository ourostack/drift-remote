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

    func testAskingForBluetooth() { check("permissionPrimer") { $0.buttons["permission.continue"] } }
    func testTheRemote() { check("connected") { $0.descendants(matching: .any)["remote.trackpad"].firstMatch } }
    func testConnectionHelp() { check("pairingHelp") { $0.navigationBars["Connection Help"] } }
    func testWhatWorks() { check("compatibilityMixed") { $0.navigationBars.firstMatch } }
    func testTheTestReport() { check("testReport") { $0.navigationBars["Test Report"] } }
    func testDiagnostics() { check("diagnostics") { $0.navigationBars["Diagnostics"] } }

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
        for (turned, at) in [(UIDeviceOrientation.portrait, "upright"), (.landscapeLeft, "on its side")] {
            XCUIDevice.shared.orientation = turned
            RunLoop.current.run(until: Date().addingTimeInterval(2.5))
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = "\(screen), \(at)"
            shot.lifetime = .keepAlways
            add(shot)
            // Turning a large iPhone on its side once opened Connection Help beside the remote, unasked.
            if screen == "connected" || screen == "permissionPrimer" {
                XCTAssertFalse(app.navigationBars["Connection Help"].exists, "\(screen), \(at): Connection Help opened by itself",
                               file: file, line: line)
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
