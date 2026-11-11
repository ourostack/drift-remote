import UIKit
import XCTest

/// Photographs the App Store scenes: every fixture screen the listing can use, at the simulator's native size.
/// scripts/store-frames/render.mjs then frames the scenes that distribution/app-store/frames/spec.json picks.
///
/// Only the Store scenes workflow runs it, with `DRIFT_STORE_SCENES=1` (passed as TEST_RUNNER_DRIFT_STORE_SCENES);
/// every other run of this target skips it. The workflow sets the status bar to 9:41 with full bars and battery and
/// the locale to en_US first. It always takes every scene in `Self.scenes`, so choosing or re-captioning shots in
/// spec.json never needs another Mac run.
@MainActor
final class StoreScenesUITests: XCTestCase {
    /// Scene name, the fixture it launches, the element that proves the screen is up, and any taps that finish the
    /// screen before the photo.
    private struct Scene {
        let name: String
        let fixture: String
        let ready: (XCUIApplication) -> XCUIElement
        var prepare: (XCUIApplication) -> Void = { _ in }
    }

    /// Long enough for the sheet presentation and the status dot's glow to finish.
    private static let settle: TimeInterval = 3

    private static let scenes: [Scene] = [
        Scene(name: "remote", fixture: "connected") { $0.descendants(matching: .any)["remote.trackpad"] },
        Scene(name: "ready", fixture: "readyToPair") { $0.staticTexts["remote.status.title"] },
        Scene(name: "help", fixture: "pairingHelp") { $0.navigationBars["Connection Help"] },
        Scene(name: "works", fixture: "compatibilityMixed") { $0.navigationBars["What Works"] },
        Scene(name: "report", fixture: "testReport") { $0.navigationBars["Test Report"] },
        // Open the raw data, so the shot shows exactly what Drift keeps: connection state, no names or identifiers.
        Scene(name: "diagnostics", fixture: "diagnostics", ready: { $0.navigationBars["Diagnostics"] }, prepare: { app in
            app.buttons["diagnostics.raw.toggle"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["diagnostics.raw"].waitForExistence(timeout: 10), "Raw diagnostics did not open.")
        }),
    ]

    override func setUpWithError() throws {
        continueAfterFailure = false
        executionTimeAllowance = 600
    }

    func testStoreScenes() throws {
        guard ProcessInfo.processInfo.environment["DRIFT_STORE_SCENES"] == "1" else {
            throw XCTSkip("DRIFT_STORE_SCENES is not set; only the Store scenes workflow runs this test.")
        }
        XCUIDevice.shared.orientation = .portrait
        for scene in Self.scenes {
            photograph(scene, as: scene.name, landscape: false)
        }
        // iPad also shows the remote in landscape, where the buttons stand beside the trackpad.
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            photograph(Self.scenes[0], as: "remote-landscape", landscape: true)
            XCUIDevice.shared.orientation = .portrait
        }
    }

    private func photograph(_ scene: Scene, as name: String, landscape: Bool) {
        let app = XCUIApplication()
        app.launchArguments = ["-drift-fixture", scene.fixture, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(scene.ready(app).waitForExistence(timeout: 20), "Scene \(name) did not appear.")
        scene.prepare(app)
        Thread.sleep(forTimeInterval: Self.settle)
        // Redraw through UIImage so the pixels stand the way the screen does, whatever orientation the raw capture
        // carries.
        let image = XCUIScreen.main.screenshot().image
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = true
        let png = UIGraphicsImageRenderer(size: image.size, format: format).pngData { _ in image.draw(at: .zero) }
        XCTAssertEqual(image.size.width > image.size.height, landscape, "Scene \(name) is not \(landscape ? "landscape" : "portrait").")
        let attachment = XCTAttachment(data: png, uniformTypeIdentifier: "public.png")
        attachment.name = "scene-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        app.terminate()
    }
}
