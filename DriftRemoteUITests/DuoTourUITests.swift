import OuroFeel
import OuroFeelCore
import OuroHXTesting
import XCTest

// No feel.picturesMoveOn: Drift shows no picture that becomes another. Its drawings are symbols and a small moon.

/// Drift on a real iPhone Duo simulator, folded by Xcode's Device Hub: open wide, the book held half open, shut on
/// the cover screen, stood half open on a table, open tall, and shut sideways, with Help and the keyboard up. In
/// every pose nothing to touch or read sits on the fold, and the remote uses the whole screen.
///
/// Only the Duo tour workflow runs it (.github/workflows/duo-tour.yml): it needs Xcode 27.1, an iPhone Duo and
/// `ouro-devicehub serve`, which moves the hinge when `OuroDuoHinge` asks. Everywhere else it skips. Each pose is
/// photographed twice into the run's artifact: `shots/<name>.png` is the Mac's screen, showing how the Duo is held,
/// and `shots/app-<name>.png` is the app's own screen.
@MainActor
final class DuoTourUITests: XCTestCase {
    /// How long to wait for the app, and for the Mac to move the hinge. A wait ends as soon as it happens, so these cost
    /// time only when a test fails. While a Duo starts for the first time its Mac can be swamped (a load of 300 to 500 on
    /// three cores): Device Hub then took over 90 s to press Open, and pressed it in seconds later (drift-remote#47).
    private let patience: TimeInterval = 60
    private let hingePatience: TimeInterval = 300
    private var shots: URL?
    private var app: XCUIApplication!
    private var hinge: OuroDuoHinge!

    private let buttons = ["back", "type", "home", "volumeDown", "playPause", "volumeUp"].map { "remote.control.\($0)" }
    private var remote: [String] { buttons + ["remote.trackpad", "remote.status", "remote.sleep", "remote.more"] }

    override func setUpWithError() throws {
        continueAfterFailure = true
        executionTimeAllowance = 900
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private var fold: XCUIElement { element("ouro.fold") }
    private var window: CGRect { app.windows.firstMatch.frame }

    private func launch(_ fixture: String) {
        app.terminate()
        app.launchArguments = ["-drift-fixture", fixture, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
    }

    private func waitUntil(_ what: String, _ holds: @escaping () -> Bool) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in holds() }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: patience), .completed, what)
    }

    /// The app's own screen, saved beside the Mac's picture of the same pose. The simulator shares the Mac's disk.
    private func keep(_ name: String) throws {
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
        for result in OuroFeel(app).look() where !result.passed {
            XCTFail("\(name): \(result.text)")
        }
    }

    /// Everything named is on screen, whole, and clear of the fold when there is one.
    private func assertWhole(_ identifiers: [String], pose: String) {
        let crease = fold.exists ? fold.frame : .null
        for identifier in identifiers {
            let frame = element(identifier).frame
            XCTAssertFalse(frame.isEmpty, "\(pose): \(identifier) is missing")
            XCTAssertFalse(frame.intersects(crease), "\(pose): \(identifier) at \(frame) crosses the fold at \(crease)")
            XCTAssertTrue(window.insetBy(dx: -0.5, dy: -0.5).contains(frame), "\(pose): \(identifier) at \(frame) runs off \(window)")
        }
        for button in buttons where identifiers.contains(button) {
            XCTAssertGreaterThanOrEqual(min(element(button).frame.width, element(button).frame.height), 59.5, "\(pose): \(button) is small")
        }
    }

    /// Open wide: the trackpad on one page, the buttons on the other.
    private func assertBook(_ pose: String, buttonsOnLeft: Bool = false) {
        XCTAssertTrue(fold.waitForExistence(timeout: patience), "\(pose): the Duo should be a book")
        waitUntil("\(pose): the fold stands upright") { self.fold.frame.height > self.fold.frame.width }
        waitUntil("\(pose): the trackpad has its own page") {
            let pad = self.element("remote.trackpad").frame, button = self.element("remote.control.playPause").frame
            return buttonsOnLeft ? button.maxX <= self.fold.frame.minX && pad.minX >= self.fold.frame.maxX
                : pad.maxX <= self.fold.frame.minX && button.minX >= self.fold.frame.maxX
        }
        assertWhole(remote, pose: pose)
        let pad = element("remote.trackpad").frame
        XCTAssertGreaterThanOrEqual(pad.width, 300, "\(pose): the trackpad should fill its page's width")
        XCTAssertGreaterThanOrEqual(pad.height, window.height * 0.7, "\(pose): the trackpad should fill its page's height")
    }

    /// Open tall: the whole remote on the lower half, which lies flat.
    private func assertTabletop(_ pose: String) {
        XCTAssertTrue(fold.waitForExistence(timeout: patience), "\(pose): the Duo should be two halves")
        waitUntil("\(pose): the fold lies across") { self.fold.frame.width > self.fold.frame.height }
        waitUntil("\(pose): the remote is on the lower half") { self.element("remote.trackpad").frame.minY >= self.fold.frame.maxY }
        assertWhole(remote, pose: pose)
        XCTAssertGreaterThanOrEqual(element("remote.trackpad").frame.height, 120, "\(pose): the trackpad should keep its share")
    }

    /// Shut: one remote that fills the cover screen, and no fold to lay out around.
    private func assertCover(_ pose: String) {
        waitUntil("\(pose): the cover screen has no fold") { !self.fold.exists }
        XCTAssertTrue(element("remote.trackpad").waitForExistence(timeout: patience))
        assertWhole(remote, pose: pose)
    }

    /// The keyboard is up, and the line, Done and the trackpad are all clear of it.
    private func assertTyping(_ pose: String, trackpad: Bool = true) {
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: patience), "\(pose): the keyboard should be up")
        app.putKeyboardTipAway()
        waitUntil("\(pose): the line should sit above the keyboard") {
            let line = self.element("type.line").frame
            return !line.isEmpty && line.maxY <= self.app.keyboards.firstMatch.frame.minY + 1
        }
        assertWhole(["type.line", "type.done", "type.hint"] + (trackpad ? ["remote.trackpad"] : []), pose: pose)
        if trackpad {
            XCTAssertGreaterThanOrEqual(element("remote.trackpad").frame.height, 100, "\(pose): the trackpad has to be usable")
        }
    }

    private func openHelp() {
        element("remote.more").tap()
        app.buttons["Help"].firstMatch.tap()
        XCTAssertTrue(element("help.content").waitForExistence(timeout: patience), "Help should open")
    }

    private func closeHelp() {
        app.buttons["Close Help"].firstMatch.tap()
        XCTAssertTrue(element("help.content").waitForNonExistence(timeout: patience), "Help should close")
    }

    func testARealDuoThroughEveryPose() throws {
        guard let directory = ProcessInfo.processInfo.environment["OURO_DUO_POSTURE_DIR"], !directory.isEmpty else {
            throw XCTSkip("Needs an iPhone Duo and ouro-devicehub serve; the Duo tour workflow runs it.")
        }
        shots = URL(fileURLWithPath: directory, isDirectory: true).appendingPathComponent("shots", isDirectory: true)
        hinge = try OuroDuoHinge(timeout: hingePatience)
        app = XCUIApplication()
        try hinge.set(.open)
        launch("connected")

        // Open wide: a book, and a slide still moves the pointer.
        assertBook("open wide")
        try keep("01-open-wide")
        let trackpad = element("remote.trackpad")
        trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: trackpad.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.4)))
        XCTAssertTrue((element("remote.trackpad.trace").value as? String ?? "").contains("motion"), "open wide: a slide should move the pointer")

        // Issue 19: the buttons move to the other page, and back.
        element("remote.more").tap()
        app.buttons["Move buttons to the left"].firstMatch.tap()
        assertBook("buttons on the left", buttonsOnLeft: true)
        try keep("02-buttons-on-the-left")
        element("remote.more").tap()
        app.buttons["Move buttons to the right"].firstMatch.tap()
        assertBook("buttons back on the right")

        openHelp()
        XCTAssertFalse(app.buttons["Close Help"].firstMatch.frame.intersects(fold.frame), "open wide: Help stays off the fold")
        try keep("03-open-wide-help")
        app.openIdeas()
        XCTAssertFalse(app.buttons["Close"].firstMatch.frame.intersects(fold.frame), "open wide: the ideas stay off the fold")
        XCTAssertFalse(app.ideasPaper.frame.intersects(fold.frame), "open wide: the ideas stay off the fold")
        try keep("03-open-wide-ideas")
        app.closeIdeas()
        closeHelp()

        // The book held half open is still a book.
        try hinge.set(.partiallyOpen)
        assertBook("half open")
        try keep("04-half-open")

        // Shut: the cover screen is a whole remote.
        try hinge.set(.closed)
        assertCover("closed")
        try keep("05-closed")

        // Typing on the cover, where the room is shortest: a line too long to fit, then the keyboard put away.
        element("remote.control.type").tap()
        assertTyping("closed, typing")
        app.typeText("the grand budapest hotel and other films about hotels")
        waitUntil("the line should read what was typed") { self.element("type.line").value as? String == "the grand budapest hotel and other films about hotels" }
        assertTyping("closed, a long line")
        try keep("06-closed-typing")
        element("type.done").tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: patience), "closed: Done should put the keyboard away")
        assertCover("closed after typing")
        try keep("07-closed-after-typing")

        // Help fills the cover, so its close button has to stay clear of the clock. It's still open when the Duo is.
        openHelp()
        XCTAssertTrue(app.buttons["Close Help"].firstMatch.isHittable, "closed: Help can be closed")
        try keep("07-closed-help")
        app.openIdeas()
        app.ideasPaper.tap()
        app.ideasPaper.typeText("a night light")
        try keep("07-closed-ideas")
        try hinge.set(.open)
        XCTAssertTrue(fold.waitForExistence(timeout: patience))
        XCTAssertTrue(element("help.content").waitForExistence(timeout: patience), "opened with Help up: Help should still be open")
        XCTAssertTrue(app.ideasPaper.waitForExistence(timeout: patience), "opened with the ideas up: they should still be open")
        XCTAssertEqual(app.ideasPaper.value as? String, "a night light", "what was being written should still be there")
        app.closeIdeas()
        closeHelp()

        // Typing on the open book.
        element("remote.control.type").tap()
        assertTyping("open wide, typing")
        try keep("08-open-wide-typing")
        element("type.done").tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: patience))

        // Turned a quarter and bent: stood on a table like a small laptop.
        try hinge.rotateRight()
        try hinge.set(.partiallyOpen)
        assertTabletop("standing")
        try keep("09-standing")

        // Issue 20: flat again, still tall, the same two halves, so nothing lies on the crease.
        try hinge.set(.open)
        assertTabletop("open tall")
        try keep("10-open-tall")
        element("remote.control.type").tap()
        assertTyping("open tall, typing")
        app.typeText("moon")
        waitUntil("the line should read what was typed") { self.element("type.line").value as? String == "moon" }
        assertTyping("open tall, typed")
        try keep("11-open-tall-typing")
        element("type.done").tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: patience))
        openHelp()
        try keep("12-open-tall-help")
        closeHelp()

        // Shut while turned: the cover screen sideways is still a whole remote.
        try hinge.set(.closed)
        assertCover("closed sideways")
        try keep("13-closed-sideways")
        element("remote.control.type").tap()
        assertTyping("closed sideways, typing", trackpad: false)
        try keep("14-closed-sideways-typing")
        element("type.done").tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: patience))
        openHelp()
        XCTAssertTrue(app.buttons["Close Help"].isHittable, "Help can't be closed on the shut Duo held sideways")
        try keep("22-closed-sideways-help")
        closeHelp()

        // Back to open wide and upright, as it started.
        try hinge.set(.open)
        for _ in 0..<3 { try hinge.rotateRight() }

        // The first screens, and the dark one.
        for (fixture, name, sign) in [("readyToPair", "15-connect", "setup.title"), ("found", "18-found", "nearby.device"), ("foundAgain", "19-found-again", "nearby.device"), ("night", "16-night", "night.cover")] {
            launch(fixture)
            XCTAssertTrue(element(sign).waitForExistence(timeout: patience), name)
            try keep(name)
        }
        try hinge.set(.closed)
        launch("readyToPair")
        XCTAssertTrue(element("setup.title").waitForExistence(timeout: patience))
        try keep("17-closed-connect")
        for (fixture, name) in [("found", "20-closed-found"), ("foundAgain", "21-closed-found-again")] {
            launch(fixture)
            XCTAssertTrue(element("nearby.device").waitForExistence(timeout: patience), name)
            try keep(name)
        }
        try hinge.set(.open)
    }
}
