import OuroHXTesting
import XCTest

/// Drift on a real iPhone Duo simulator, folded by Xcode's Device Hub: open wide, the book held half open, shut on
/// the cover screen, stood half open on a table, open tall, and shut sideways. In every pose nothing to touch or read
/// sits on the fold, and the remote uses the whole screen.
///
/// Only the Duo tour workflow runs it (.github/workflows/duo-tour.yml): it needs Xcode 27.1, an iPhone Duo and
/// `ouro-devicehub serve`, which moves the hinge when `OuroDuoHinge` asks. Everywhere else it skips. Each pose is
/// photographed twice into the run's artifact: `shots/<name>.png` is the Mac's screen, showing how the Duo is held,
/// and `shots/app-<name>.png` is the app's own screen.
@MainActor
final class DuoTourUITests: XCTestCase {
    private let patience: TimeInterval = 20
    private var shots: URL?

    override func setUpWithError() throws {
        continueAfterFailure = true
        executionTimeAllowance = 900
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// The app's own screen, saved beside the Mac's picture of the same pose. The simulator shares the Mac's disk.
    private func keep(_ app: XCUIApplication, _ name: String, hinge: OuroDuoHinge) throws {
        try hinge.shot(name)
        let screenshot = app.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let shots {
            try FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
            try screenshot.pngRepresentation.write(to: shots.appendingPathComponent("app-\(name).png"))
        }
    }

    private var controls: [String] { ["remote.control.back", "remote.control.home", "remote.control.playPause"] }

    /// Everything named is on screen, whole, and clear of the fold.
    private func assertClearOfTheFold(_ app: XCUIApplication, _ identifiers: [String], pose: String, file: StaticString = #filePath, line: UInt = #line) {
        let fold = element(app, "ouro.fold").frame
        let window = app.windows.firstMatch.frame
        for identifier in identifiers {
            let frame = element(app, identifier).frame
            XCTAssertFalse(frame.isEmpty, "\(pose): \(identifier) is missing", file: file, line: line)
            XCTAssertFalse(frame.intersects(fold), "\(pose): \(identifier) at \(frame) crosses the fold at \(fold)", file: file, line: line)
            XCTAssertTrue(window.insetBy(dx: -0.5, dy: -0.5).contains(frame), "\(pose): \(identifier) at \(frame) runs off the screen \(window)", file: file, line: line)
        }
    }

    /// Open wide: status and buttons on the left page, the trackpad on the right.
    private func assertBook(_ app: XCUIApplication, pose: String) {
        let fold = element(app, "ouro.fold")
        XCTAssertTrue(fold.waitForExistence(timeout: patience), "\(pose): the Duo should be a book")
        XCTAssertGreaterThan(fold.frame.height, fold.frame.width, "\(pose): the fold stands upright: \(fold.frame)")
        let trackpad = element(app, "remote.trackpad")
        XCTAssertTrue(trackpad.waitForExistence(timeout: patience))
        assertClearOfTheFold(app, controls + ["remote.trackpad", "remote.status.title", "remote.legend", "remote.help"], pose: pose)
        XCTAssertGreaterThanOrEqual(trackpad.frame.minX, fold.frame.maxX, "\(pose): the trackpad belongs on the right page")
        for identifier in controls + ["remote.status.title", "remote.legend", "remote.help"] {
            XCTAssertLessThanOrEqual(element(app, identifier).frame.maxX, fold.frame.minX, "\(pose): \(identifier) belongs on the left page")
        }
        // The trackpad has its page: it starts beside the fold and runs to the safe edge.
        // (The Duo keeps the clock in a strip down its camera side, so a page is narrower than half the glass.)
        let window = app.windows.firstMatch.frame
        XCTAssertLessThanOrEqual(trackpad.frame.minX, fold.frame.maxX + 48, "\(pose): the trackpad should start beside the fold")
        XCTAssertGreaterThanOrEqual(trackpad.frame.width, 300, "\(pose): the trackpad should fill its page's width")
        XCTAssertGreaterThanOrEqual(trackpad.frame.height, window.height * 0.7, "\(pose): the trackpad should fill its page's height")
    }

    /// Open tall: status on the upper half, the trackpad and buttons on the lower.
    private func assertTabletop(_ app: XCUIApplication, pose: String) {
        let fold = element(app, "ouro.fold")
        XCTAssertTrue(fold.waitForExistence(timeout: patience), "\(pose): the Duo should be two halves")
        let trackpad = element(app, "remote.trackpad")
        XCTAssertTrue(trackpad.waitForExistence(timeout: patience))
        let turned = NSPredicate { _, _ in fold.frame.width > fold.frame.height }
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: turned, object: nil)], timeout: patience), .completed,
                       "\(pose): the fold lies across: \(fold.frame)")
        assertClearOfTheFold(app, controls + ["remote.trackpad", "remote.status.title", "remote.legend", "remote.help"], pose: pose)
        for identifier in controls + ["remote.trackpad"] {
            XCTAssertGreaterThanOrEqual(element(app, identifier).frame.minY, fold.frame.maxY, "\(pose): \(identifier) belongs on the lower half, which lies flat")
        }
        for identifier in ["remote.status.title", "remote.legend", "remote.help"] {
            XCTAssertLessThanOrEqual(element(app, identifier).frame.maxY, fold.frame.minY, "\(pose): \(identifier) belongs on the upper half")
        }
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThanOrEqual(trackpad.frame.width, window.width - 80, "\(pose): the trackpad should fill the half's width")
        XCTAssertGreaterThanOrEqual(trackpad.frame.height, 240, "\(pose): the trackpad should keep most of the lower half")
    }

    /// Shut: one remote that fills the cover screen, and no fold to lay out around.
    private func assertCover(_ app: XCUIApplication, pose: String) {
        let trackpad = element(app, "remote.trackpad")
        XCTAssertTrue(trackpad.waitForExistence(timeout: patience))
        let fold = element(app, "ouro.fold")
        let gone = NSPredicate { _, _ in !fold.exists }
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: gone, object: nil)], timeout: patience), .completed,
                       "\(pose): the cover screen has no fold")
        let window = app.windows.firstMatch.frame
        // The cover keeps the clock in a strip down its camera side; the remote fills the rest.
        XCTAssertLessThanOrEqual(trackpad.frame.minX, 24, "\(pose): the trackpad should start at the cover's edge")
        XCTAssertGreaterThanOrEqual(trackpad.frame.width, 320, "\(pose): the trackpad should fill the cover's width")
        for identifier in controls + ["remote.status.title", "remote.help"] {
            let frame = element(app, identifier).frame
            XCTAssertFalse(frame.isEmpty, "\(pose): \(identifier) is missing")
            XCTAssertTrue(window.insetBy(dx: -0.5, dy: -0.5).contains(frame), "\(pose): \(identifier) at \(frame) runs off the cover \(window)")
        }
        for identifier in controls {
            XCTAssertGreaterThanOrEqual(element(app, identifier).frame.minY, trackpad.frame.maxY, "\(pose): \(identifier) belongs under the trackpad")
        }
    }

    func testARealDuoThroughEveryPose() throws {
        guard let directory = ProcessInfo.processInfo.environment["OURO_DUO_POSTURE_DIR"], !directory.isEmpty else {
            throw XCTSkip("Needs an iPhone Duo and ouro-devicehub serve; the Duo tour workflow runs it.")
        }
        shots = URL(fileURLWithPath: directory, isDirectory: true).appendingPathComponent("shots", isDirectory: true)
        let hinge = try OuroDuoHinge()
        try hinge.set(.open)

        let app = XCUIApplication()
        app.launchArguments = ["-drift-fixture", "connected", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        // Open wide: a book.
        assertBook(app, pose: "open wide")
        try keep(app, "1-open-wide", hinge: hinge)

        // A glide on the right page still moves the pointer.
        let trackpad = element(app, "remote.trackpad")
        trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.4)))
        let trace = element(app, "remote.trackpad.trace")
        XCTAssertTrue((trace.value as? String ?? "").contains("motion"), "open wide: a glide should move the pointer; trace \(String(describing: trace.value))")

        // Help opens on the left page; the whole remote moves to the right page and stays live.
        element(app, "remote.help").tap()
        let help = app.navigationBars["Connection Help"]
        XCTAssertTrue(help.waitForExistence(timeout: patience), "open wide: Help should open")
        let fold = element(app, "ouro.fold")
        XCTAssertLessThanOrEqual(help.frame.maxX, fold.frame.minX, "open wide: Help belongs on the left page, not across the fold")
        XCTAssertLessThanOrEqual(element(app, "pairing.sheet").frame.maxX, fold.frame.minX, "open wide: all of Help stays on the left page")
        for identifier in controls + ["remote.trackpad", "remote.status.title"] {
            XCTAssertGreaterThanOrEqual(element(app, identifier).frame.minX, fold.frame.maxX, "open wide with Help: \(identifier) belongs on the right page")
        }
        try keep(app, "2-open-wide-help", hinge: hinge)
        help.buttons["Done"].tap()
        assertBook(app, pose: "open wide after Help")

        // The book held half open is still a book.
        try hinge.set(.partiallyOpen)
        assertBook(app, pose: "half open")
        try keep(app, "3-half-open", hinge: hinge)

        // Shut: the cover screen is a whole remote.
        try hinge.set(.closed)
        assertCover(app, pose: "closed")
        try keep(app, "4-closed", hinge: hinge)

        // Help opened on the cover is still open when the Duo is: it moves to the left page instead of closing.
        element(app, "remote.help").tap()
        XCTAssertTrue(help.waitForExistence(timeout: patience), "closed: Help should open over the cover's remote")
        try hinge.set(.open)
        XCTAssertTrue(fold.waitForExistence(timeout: patience), "opened with Help up: the Duo should be a book")
        XCTAssertTrue(help.waitForExistence(timeout: patience), "opened with Help up: Help should still be open")
        XCTAssertLessThanOrEqual(element(app, "pairing.sheet").frame.maxX, fold.frame.minX, "opened with Help up: Help belongs on the left page")
        XCTAssertGreaterThanOrEqual(element(app, "remote.trackpad").frame.minX, fold.frame.maxX, "opened with Help up: the remote stays live on the right page")
        // And shut again with Help up, it is a sheet over the cover again.
        try hinge.set(.closed)
        XCTAssertTrue(help.waitForExistence(timeout: patience), "shut with Help up: Help should still be open")
        help.buttons["Done"].tap()
        assertCover(app, pose: "closed after Help")

        // Opened again, turned a quarter and bent: stood on a table like a small laptop.
        try hinge.set(.open)
        try hinge.rotateRight()
        try hinge.set(.partiallyOpen)
        assertTabletop(app, pose: "standing")
        try keep(app, "5-standing", hinge: hinge)

        // Flat again, still tall: the same two halves, so nothing lies on the crease.
        try hinge.set(.open)
        assertTabletop(app, pose: "open tall")
        try keep(app, "6-open-tall", hinge: hinge)

        // Help opens on the upper half; the remote keeps the lower half.
        element(app, "remote.help").tap()
        XCTAssertTrue(help.waitForExistence(timeout: patience), "open tall: Help should open")
        XCTAssertLessThanOrEqual(element(app, "pairing.sheet").frame.maxY, fold.frame.minY, "open tall: Help belongs on the upper half")
        for identifier in controls + ["remote.trackpad", "remote.status.title"] {
            XCTAssertGreaterThanOrEqual(element(app, identifier).frame.minY, fold.frame.maxY, "open tall with Help: \(identifier) belongs on the lower half")
        }
        try keep(app, "7-open-tall-help", hinge: hinge)
        help.buttons["Done"].tap()

        // Shut while turned: the cover screen sideways is still a whole remote.
        try hinge.set(.closed)
        let sideways = element(app, "remote.trackpad")
        XCTAssertTrue(sideways.waitForExistence(timeout: patience))
        XCTAssertFalse(element(app, "ouro.fold").exists, "closed sideways: the cover screen has no fold")
        for identifier in controls + ["remote.help"] {
            XCTAssertTrue(element(app, identifier).isHittable, "closed sideways: \(identifier) should be on screen")
        }
        try keep(app, "8-closed-sideways", hinge: hinge)

        // Leave the Duo open wide and upright, as it started.
        try hinge.set(.open)
        try hinge.rotateRight()
        try hinge.rotateRight()
        try hinge.rotateRight()

        // Launched straight into Help on the open Duo (as the App Store's picture is taken), Help is on the left page.
        app.terminate()
        app.launchArguments = ["-drift-fixture", "pairingHelp", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(fold.waitForExistence(timeout: patience), "launched into Help: the Duo should be a book")
        XCTAssertTrue(help.waitForExistence(timeout: patience), "launched into Help: Help should be open")
        let sheet = element(app, "pairing.sheet")
        let settled = NSPredicate { _, _ in sheet.exists && sheet.frame.maxX <= fold.frame.minX }
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: settled, object: nil)], timeout: patience), .completed,
                       "launched into Help: Help belongs on the left page")
        try keep(app, "9-launched-into-help", hinge: hinge)
    }
}
