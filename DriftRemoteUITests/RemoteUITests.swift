import XCTest

@MainActor
final class RemoteUITests: XCTestCase {
    private func launch(_ fixture: String, extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-drift-fixture", fixture, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extraArguments
        app.launch()
        return app
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        let scrollView = app.scrollViews["report.scroll"]
        for _ in 0..<32 {
            if waitForComfortableHittability(element, in: scrollView, app: app) { return }
            guard scrollView.exists else {
                app.swipeUp()
                continue
            }
            let visibleFrame = scrollView.frame.insetBy(dx: 0, dy: 20)
            let moveContentUp = element.frame.midY >= visibleFrame.midY
            drag(scrollView, movingContentUp: moveContentUp, distance: 0.15)
        }
    }

    private func drag(
        _ scrollView: XCUIElement,
        movingContentUp: Bool,
        distance: CGFloat
    ) {
        let startY = movingContentUp ? 0.5 + distance : 0.5
        let endY = movingContentUp ? 0.5 : 0.5 + distance
        scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: startY)).press(
            forDuration: 0.1,
            thenDragTo: scrollView.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: endY)),
            withVelocity: .slow,
            thenHoldForDuration: 0
        )
    }

    private func revealAbove(_ element: XCUIElement, in app: XCUIApplication) {
        let scrollView = app.scrollViews["report.scroll"]
        for _ in 0..<8 where !isComfortablyHittable(element, in: scrollView, app: app) {
            scrollView.exists ? scrollView.swipeDown() : app.swipeDown()
        }
    }

    private func isComfortablyHittable(
        _ element: XCUIElement,
        in scrollView: XCUIElement,
        app: XCUIApplication
    ) -> Bool {
        guard element.isHittable else { return false }
        if app.keyboards.firstMatch.exists, element.frame.intersects(app.keyboards.firstMatch.frame) { return false }
        guard scrollView.exists else { return true }
        let visibleFrame = scrollView.frame.insetBy(dx: 0, dy: 20)
        return visibleFrame.contains(CGPoint(x: element.frame.midX, y: element.frame.midY))
    }

    private func waitForComfortableHittability(
        _ element: XCUIElement,
        in scrollView: XCUIElement,
        app: XCUIApplication
    ) -> Bool {
        guard isComfortablyFramed(element, in: scrollView, app: app) else { return false }
        guard !element.isHittable else { return true }
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hittable == true"),
            object: element
        )
        _ = XCTWaiter.wait(for: [expectation], timeout: 0.5)
        return isComfortablyHittable(element, in: scrollView, app: app)
    }

    private func isComfortablyFramed(
        _ element: XCUIElement,
        in scrollView: XCUIElement,
        app: XCUIApplication
    ) -> Bool {
        if app.keyboards.firstMatch.exists, element.frame.intersects(app.keyboards.firstMatch.frame) { return false }
        guard scrollView.exists else { return element.exists }
        let visibleFrame = scrollView.frame.insetBy(dx: 0, dy: 20)
        return visibleFrame.contains(CGPoint(x: element.frame.midX, y: element.frame.midY))
    }

    private func assertMinimumActivationSize(
        _ element: XCUIElement,
        identifier: String,
        in app: XCUIApplication,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        guard element.waitForExistence(timeout: 2) else {
            XCTFail("Missing app-owned activation element \(identifier)", file: file, line: line)
            return
        }
        reveal(element, in: app)
        let reportScroll = app.scrollViews["report.scroll"]
        let scrollDescription = reportScroll.exists ? "\(reportScroll.frame)" : "not a report sheet"
        XCTAssertTrue(
            element.isHittable,
            "\(identifier) is not hittable; element=\(element.frame), scroll=\(scrollDescription)",
            file: file,
            line: line
        )
        XCTAssertGreaterThanOrEqual(
            element.frame.width,
            43.5,
            "\(identifier) is narrower than 44 points: \(element.frame)",
            file: file,
            line: line
        )
        XCTAssertGreaterThanOrEqual(
            element.frame.height,
            43.5,
            "\(identifier) is shorter than 44 points: \(element.frame)",
            file: file,
            line: line
        )
    }

    private func replaceText(in element: XCUIElement, with text: String) {
        element.tap()
        if !waitForKeyboardFocus(in: element, timeout: 0.5) {
            element.tap()
        }
        guard waitForKeyboardFocus(in: element, timeout: 2) else {
            XCTFail("\(element.identifier) did not acquire keyboard focus")
            return
        }
        let existing = element.value as? String
        let existingCount = existing == element.placeholderValue ? 0 : existing?.count ?? 0
        if existingCount > 0 {
            element.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existingCount))
        }
        if !text.isEmpty { element.typeText(text) }
    }

    private func waitForKeyboardFocus(in element: XCUIElement, timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"),
            object: element
        )
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    private func waitForValue(_ expectedValue: String, in element: XCUIElement, timeout: TimeInterval = 2) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", expectedValue),
            object: element
        )
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    private func resetReport(in app: XCUIApplication) {
        let reset = app.buttons["report.reset"]
        reveal(reset, in: app)
        reset.tap()
        let confirmation = app.buttons["Reset Report"]
        if !confirmation.waitForExistence(timeout: 0.5) {
            reset.tap()
        }
        guard confirmation.waitForExistence(timeout: 2) else {
            XCTFail("Reset confirmation did not appear")
            return
        }
        confirmation.tap()
    }

    func testConnectedRemoteHasTrackpadAndControls() {
        let app = launch("connected")
        XCTAssertEqual(app.staticTexts["remote.status.title"].label, "Connected")
        XCTAssertTrue(app.descendants(matching: .any)["remote.trackpad"].exists)
        XCTAssertTrue(app.buttons["remote.control.back"].exists)
        XCTAssertTrue(app.buttons["remote.control.home"].exists)
        XCTAssertTrue(app.buttons["remote.control.playPause"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["remote.trackpad.trace"].exists)
        XCTAssertEqual(app.buttons["remote.help"].label, "Connection help")
    }

    func testAccessibilityStatusHeaderRetainsCompleteUndimmedMeaning() {
        let app = launch(
            "disconnected",
            extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        )
        let title = app.staticTexts["remote.status.title"]
        let detail = app.staticTexts["remote.status.detail"]
        let help = app.buttons["remote.help"]
        let trackpad = app.descendants(matching: .any)["remote.trackpad"]

        XCTAssertTrue(title.waitForExistence(timeout: 2))
        XCTAssertTrue(detail.exists)
        XCTAssertTrue(help.exists)
        XCTAssertTrue(trackpad.exists)
        XCTAssertEqual(title.label, "Looking for your device")
        XCTAssertEqual(detail.label, "Wake the other device and keep Drift open.")
        XCTAssertGreaterThanOrEqual(
            title.frame.height,
            90,
            "Accessibility5 status title is still constrained to one clipped line: \(title.frame)"
        )
        XCTAssertGreaterThanOrEqual(
            detail.frame.height,
            60,
            "Accessibility5 status detail is still constrained instead of wrapping: \(detail.frame)"
        )
        XCTAssertLessThan(
            detail.frame.maxY,
            trackpad.frame.minY,
            "Expanded status content overlaps the trackpad: detail=\(detail.frame), trackpad=\(trackpad.frame)"
        )
    }

    func testAccessibilityConnectedStatusHasNoClippedText() throws {
        let app = launch(
            "connected",
            extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        )
        XCTAssertTrue(app.descendants(matching: .any)["remote.trackpad"].waitForExistence(timeout: 2))
        try app.performAccessibilityAudit(for: .textClipped)
    }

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
        XCTAssertTrue(app.navigationBars["Connection Help"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.descendants(matching: .any)["pairing.target"].exists)
        XCTAssertTrue(app.staticTexts["Test & Support"].exists)
        let whatWorks = app.buttons["pairing.whatWorks"]
        let report = app.buttons["pairing.report"]
        let diagnostics = app.buttons["pairing.diagnostics"]
        XCTAssertTrue(whatWorks.exists)
        XCTAssertTrue(report.exists)
        XCTAssertTrue(diagnostics.exists)
        XCTAssertLessThan(whatWorks.frame.midY, report.frame.midY)
        XCTAssertLessThan(report.frame.midY, diagnostics.frame.midY)
    }

    func testPairingHelpActivationFramesAndTargetSelectionMeetMinimumSize() {
        let app = launch("pairingHelp", extraArguments: ["-drift-target", "ipad"])
        XCTAssertTrue(app.navigationBars["Connection Help"].waitForExistence(timeout: 2))

        let ipad = app.buttons["pairing.target.ipad"]
        let iphone = app.buttons["pairing.target.iphone"]
        assertMinimumActivationSize(ipad, identifier: "pairing.target.ipad", in: app)
        assertMinimumActivationSize(iphone, identifier: "pairing.target.iphone", in: app)
        XCTAssertTrue(ipad.isSelected)
        XCTAssertFalse(iphone.isSelected)

        iphone.tap()
        XCTAssertFalse(ipad.isSelected)
        XCTAssertTrue(iphone.isSelected)

        for identifier in ["pairing.whatWorks", "pairing.report", "pairing.diagnostics"] {
            assertMinimumActivationSize(app.buttons[identifier], identifier: identifier, in: app)
        }
    }

    func testPairingTargetSelectorHasAStableHumanNameAndSelectedChoiceSemantics() {
        let app = launch("pairingHelp", extraArguments: ["-drift-target", "ipad"])
        XCTAssertTrue(app.navigationBars["Connection Help"].waitForExistence(timeout: 2))

        let selector = app.descendants(matching: .any)["pairing.target"]
        XCTAssertTrue(selector.waitForExistence(timeout: 2))
        XCTAssertEqual(selector.label, "Target device")

        let ipad = app.buttons["pairing.target.ipad"]
        let iphone = app.buttons["pairing.target.iphone"]
        XCTAssertEqual(ipad.label, "iPad")
        XCTAssertEqual(iphone.label, "iPhone")
        XCTAssertTrue(ipad.isSelected)
        XCTAssertFalse(iphone.isSelected)
    }

    func testCompatibilityActivationFramesMeetMinimumSize() {
        let app = launch("compatibilityMixed")
        XCTAssertTrue(app.navigationBars["What Works"].waitForExistence(timeout: 2))

        let checks = ["pointer", "click", "drag", "scroll", "back", "home", "playPause"]
        for check in checks {
            for result in ["passed", "failed"] {
                let identifier = "compatibility.\(check).\(result)"
                assertMinimumActivationSize(app.buttons[identifier], identifier: identifier, in: app)
            }
        }
        assertMinimumActivationSize(
            app.buttons["compatibility.reset"],
            identifier: "compatibility.reset",
            in: app
        )
    }

    func testReportActivationFramesMeetMinimumSize() {
        let app = launch("testReport")
        XCTAssertTrue(app.navigationBars["Test Report"].waitForExistence(timeout: 2))

        let targetPickerIdentifiers = [
            "report.targetClass",
            "report.association",
            "report.accountCorrelation"
        ]
        let targetOSIdentifiers = [
            "report.targetOS.major",
            "report.targetOS.minor",
            "report.targetOS.patch"
        ]
        let workflowPickerIdentifiers = [
            "report.workflow.connect",
            "report.workflow.reconnect",
            "report.workflow.interruptionRecovery",
            "report.workflow.videoLaunch",
            "report.workflow.playback",
            "report.workflow.sleepWake"
        ]
        let noteIdentifiers = [
            "report.videoApp",
            "report.adapterTV"
        ]

        for identifier in targetPickerIdentifiers {
            assertMinimumActivationSize(app.buttons[identifier], identifier: identifier, in: app)
        }
        for identifier in targetOSIdentifiers {
            assertMinimumActivationSize(app.textFields[identifier], identifier: identifier, in: app)
        }
        for identifier in workflowPickerIdentifiers {
            assertMinimumActivationSize(app.buttons[identifier], identifier: identifier, in: app)
        }
        for identifier in noteIdentifiers {
            assertMinimumActivationSize(app.textFields[identifier], identifier: identifier, in: app)
        }
        for identifier in ["report.share", "report.reset"] {
            assertMinimumActivationSize(app.buttons[identifier], identifier: identifier, in: app)
        }
    }

    func testWorkflowMenuCanBeActivatedFromReportSheet() {
        let app = launch("testReport")
        XCTAssertTrue(app.navigationBars["Test Report"].waitForExistence(timeout: 2))
        let scrollView = app.scrollViews["report.scroll"]
        XCTAssertTrue(scrollView.waitForExistence(timeout: 2))

        let connect = app.buttons["report.workflow.connect"]
        XCTAssertTrue(connect.waitForExistence(timeout: 2))
        reveal(connect, in: app)
        XCTAssertTrue(connect.isHittable, "Connect frame is \(connect.frame); scroll frame is \(scrollView.frame)")
        connect.tap()
        XCTAssertTrue(app.buttons["Worked"].waitForExistence(timeout: 2))
        app.buttons["Worked"].tap()
        XCTAssertEqual(connect.label, "Connect, Worked")
        connect.tap()
        XCTAssertTrue(app.buttons["Unknown"].waitForExistence(timeout: 2))
        app.buttons["Unknown"].tap()
        XCTAssertEqual(connect.label, "Connect, Unknown")
    }

    func testDiagnosticsActivationFramesMeetMinimumSize() {
        let app = launch("diagnostics")
        XCTAssertTrue(app.navigationBars["Diagnostics"].waitForExistence(timeout: 2))

        for identifier in ["diagnostics.share", "diagnostics.clear"] {
            assertMinimumActivationSize(app.buttons[identifier], identifier: identifier, in: app)
        }
    }

    func testReportIsBehindConnectionHelpAndExposesOnlyVoluntaryLocalReportControls() {
        let app = launch("pairingHelp")
        let report = app.buttons["pairing.report"]
        guard report.waitForExistence(timeout: 2) else {
            XCTFail("Test Report entry is missing from Connection Help")
            return
        }
        report.tap()

        XCTAssertTrue(app.navigationBars["Test Report"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["report.share"].exists)
        XCTAssertTrue(app.buttons["report.reset"].exists)
        XCTAssertTrue(app.buttons["report.targetClass"].exists)
        XCTAssertTrue(app.buttons["report.association"].exists)
        XCTAssertTrue(app.textFields["report.targetOS.major"].exists)
        XCTAssertTrue(app.textFields["report.targetOS.minor"].exists)
        XCTAssertTrue(app.textFields["report.targetOS.patch"].exists)
        XCTAssertTrue(app.textFields["report.videoApp"].exists)
        XCTAssertTrue(app.textFields["report.adapterTV"].exists)
        XCTAssertTrue(app.staticTexts["report.videoApp.limit"].exists)
        XCTAssertTrue(app.staticTexts["report.adapterTV.limit"].exists)
        XCTAssertTrue(app.staticTexts["report.userWarning"].exists)
        XCTAssertTrue(app.staticTexts["report.whatWorks.pointer"].exists)
        XCTAssertTrue(app.staticTexts["report.whatWorks.playPause"].exists)
        XCTAssertFalse(app.staticTexts["diagnostics.preview"].exists)
        XCTAssertFalse(app.textFields["report.diagnostics.freeText"].exists)
    }

    func testReportKeepsEveryQuestionVisiblyLabeledInOrder() {
        let app = launch("testReport")
        XCTAssertTrue(app.navigationBars["Test Report"].waitForExistence(timeout: 2))

        let targetLabels = [
            ("report.targetClass.label", "Target"),
            ("report.association.label", "Association"),
            ("report.accountCorrelation.label", "Apple Account observation"),
            ("report.targetOS.label", "Target OS")
        ]
        let workflowLabels = [
            ("report.workflow.connect.label", "Connect"),
            ("report.workflow.reconnect.label", "Reconnect"),
            ("report.workflow.interruptionRecovery.label", "Interruption recovery"),
            ("report.workflow.videoLaunch.label", "Launch video"),
            ("report.workflow.playback.label", "Playback"),
            ("report.workflow.sleepWake.label", "Sleep and wake")
        ]
        let componentLabels = [
            ("report.targetOS.major.label", "Major"),
            ("report.targetOS.minor.label", "Minor"),
            ("report.targetOS.patch.label", "Patch")
        ]

        for (identifier, title) in targetLabels + workflowLabels + componentLabels {
            let label = app.staticTexts[identifier]
            XCTAssertTrue(label.exists, "Missing persistent visible label \(identifier)")
            XCTAssertEqual(label.label, title)
        }

        for labels in [targetLabels, workflowLabels] {
            for pair in zip(labels, labels.dropFirst()) {
                XCTAssertLessThan(
                    app.staticTexts[pair.0.0].frame.midY,
                    app.staticTexts[pair.1.0].frame.midY,
                    "Visible report questions are out of order"
                )
            }
        }
    }

    func testDiagnosticsIsSeparateReadOnlyLocalShareAndClearSurface() {
        let app = launch("pairingHelp")
        let diagnostics = app.buttons["pairing.diagnostics"]
        guard diagnostics.waitForExistence(timeout: 2) else {
            XCTFail("Diagnostics entry is missing from Connection Help")
            return
        }
        diagnostics.tap()

        XCTAssertTrue(app.navigationBars["Diagnostics"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["diagnostics.preview"].exists)
        XCTAssertTrue(app.buttons["diagnostics.share"].exists)
        XCTAssertTrue(app.buttons["diagnostics.clear"].exists)
        XCTAssertFalse(app.textFields["diagnostics.freeText"].exists)
    }

    func testOptionalContextKeepsStableNamesAfterValuesAreEntered() {
        let app = launch("testReport")
        XCTAssertTrue(app.navigationBars["Test Report"].waitForExistence(timeout: 2))
        resetReport(in: app)

        let videoApp = app.textFields["report.videoApp"]
        reveal(videoApp, in: app)
        replaceText(in: videoApp, with: "Apple TV")
        XCTAssertTrue(waitForValue("Apple TV", in: videoApp))
        XCTAssertEqual(videoApp.label, "Video app")

        let adapter = app.textFields["report.adapterTV"]
        reveal(adapter, in: app)
        replaceText(in: adapter, with: "USB-C adapter")
        XCTAssertTrue(waitForValue("USB-C adapter", in: adapter))
        XCTAssertEqual(adapter.label, "Adapter or TV")
    }

    func testDebugInputTraceHasAStableHumanNameAndMeaningfulValue() {
        let app = launch("connected", extraArguments: ["-drift-inject-two-touch-scroll"])
        let trace = app.descendants(matching: .any)["remote.trackpad.trace"]

        XCTAssertTrue(trace.waitForExistence(timeout: 2))
        XCTAssertEqual(trace.label, "Input trace")
        XCTAssertTrue((trace.value as? String)?.contains("scroll") == true)
    }

    func testDiagnosticsPreviewSpeaksHumanSummaryInsteadOfRawJSON() {
        let app = launch("diagnostics")
        XCTAssertTrue(app.navigationBars["Diagnostics"].waitForExistence(timeout: 2))
        let preview = app.staticTexts["diagnostics.preview"]

        XCTAssertTrue(preview.waitForExistence(timeout: 2))
        XCTAssertEqual(preview.label, "Diagnostic summary")
        XCTAssertEqual(
            preview.value as? String,
            "Bluetooth on. Remote service ready. Target connected. Input available. No recent diagnostic events."
        )
        XCTAssertFalse(preview.label.contains("schemaVersion"))
        XCTAssertFalse((preview.value as? String)?.contains("schemaVersion") == true)
    }

    func testAccessibilityDiagnosticsPrioritizesSummaryAndKeepsRawDataOnDemand() {
        let app = launch(
            "diagnostics",
            extraArguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        )
        XCTAssertTrue(app.navigationBars["Diagnostics"].waitForExistence(timeout: 2))

        let summary = app.staticTexts["diagnostics.preview"]
        XCTAssertTrue(summary.waitForExistence(timeout: 2))
        XCTAssertEqual(summary.label, "Diagnostic summary")
        XCTAssertTrue((summary.value as? String)?.contains("Bluetooth on.") == true)

        let rawToggle = app.buttons["diagnostics.raw.toggle"]
        assertMinimumActivationSize(rawToggle, identifier: "diagnostics.raw.toggle", in: app)
        let raw = app.staticTexts["diagnostics.raw"]
        XCTAssertFalse(raw.exists, "Raw JSON should not dominate the initial Accessibility5 surface")

        rawToggle.tap()
        XCTAssertTrue(raw.waitForExistence(timeout: 2))
        XCTAssertEqual(raw.label, "Raw diagnostic data")
        XCTAssertTrue((raw.value as? String)?.contains("\"schemaVersion\":1") == true)
    }

    func testDirectSupportFixturesOpenTheirProductionSheets() {
        let report = launch("testReport")
        XCTAssertTrue(report.navigationBars["Test Report"].waitForExistence(timeout: 2))
        report.terminate()

        let diagnostics = launch("diagnostics")
        XCTAssertTrue(diagnostics.navigationBars["Diagnostics"].waitForExistence(timeout: 2))
    }

    func testReportFieldsPersistStructuredEditsAndInvokeLocalShareExporter() {
        let app = launch("testReport")
        XCTAssertTrue(app.navigationBars["Test Report"].waitForExistence(timeout: 2))
        resetReport(in: app)

        let targetClass = app.buttons["report.targetClass"]
        revealAbove(targetClass, in: app)
        targetClass.tap()
        let ipadTarget = app.buttons["iPad"]
        XCTAssertTrue(ipadTarget.waitForExistence(timeout: 2))
        ipadTarget.tap()
        XCTAssertEqual(targetClass.label, "Target, iPad")

        let major = app.textFields["report.targetOS.major"]
        let minor = app.textFields["report.targetOS.minor"]
        let patch = app.textFields["report.targetOS.patch"]
        XCTAssertTrue(major.waitForExistence(timeout: 2))

        replaceText(in: major, with: "26")
        replaceText(in: minor, with: "4")
        replaceText(in: patch, with: "1")
        XCTAssertEqual(major.value as? String, "26")
        XCTAssertEqual(minor.value as? String, "4")
        XCTAssertEqual(patch.value as? String, "1")

        replaceText(in: patch, with: "")
        XCTAssertEqual(major.value as? String, "26")
        XCTAssertEqual(minor.value as? String, "4")
        XCTAssertEqual(patch.value as? String, patch.placeholderValue)

        let videoApp = app.textFields["report.videoApp"]
        reveal(videoApp, in: app)
        replaceText(in: videoApp, with: "Safari")
        XCTAssertTrue(waitForValue("Safari", in: videoApp))

        let sharePreview = app.descendants(matching: .any)["report.share.preview"]
        XCTAssertTrue(sharePreview.waitForExistence(timeout: 2))
        let shareBytes = sharePreview.value as? String
        XCTAssertTrue(shareBytes?.contains(#""targetOS":{"kind":"unknown"}"#) == true)
        XCTAssertFalse(shareBytes?.contains(#""targetOS":{"kind":"version""#) == true)
        XCTAssertTrue(shareBytes?.contains(#""videoApp":"Safari""#) == true)

        let share = app.buttons["report.share"]
        reveal(share, in: app)
        share.tap()
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 5))
    }

    func testResetClearsIncompleteTargetOSDraftWhenPersistedValueIsUnknown() {
        let app = launch("testReport")
        XCTAssertTrue(app.navigationBars["Test Report"].waitForExistence(timeout: 2))
        resetReport(in: app)
        let major = app.textFields["report.targetOS.major"]
        revealAbove(major, in: app)
        XCTAssertTrue(major.waitForExistence(timeout: 2))
        replaceText(in: major, with: "26")
        XCTAssertEqual(major.value as? String, "26")

        resetReport(in: app)

        XCTAssertTrue(waitForValue(major.placeholderValue ?? "", in: major))
    }

    func testVoluntaryMultiwordNotesPreserveSpacesAcrossPersistenceBoundary() {
        var app = launch("testReport")
        XCTAssertTrue(app.navigationBars["Test Report"].waitForExistence(timeout: 2))
        resetReport(in: app)
        let videoApp = app.textFields["report.videoApp"]
        reveal(videoApp, in: app)
        replaceText(in: videoApp, with: "Apple TV")
        let adapter = app.textFields["report.adapterTV"]
        reveal(adapter, in: app)
        replaceText(in: adapter, with: "USB-C adapter")
        XCTAssertEqual(videoApp.value as? String, "Apple TV")
        XCTAssertEqual(adapter.value as? String, "USB-C adapter")

        app.buttons["Done"].tap()
        XCTAssertFalse(app.navigationBars["Test Report"].waitForExistence(timeout: 1))
        app.terminate()
        app = launch("testReport")
        let persistedVideoApp = app.textFields["report.videoApp"]
        let persistedAdapter = app.textFields["report.adapterTV"]
        reveal(persistedVideoApp, in: app)
        XCTAssertEqual(persistedVideoApp.value as? String, "Apple TV")
        XCTAssertEqual(persistedAdapter.value as? String, "USB-C adapter")
    }

    func testBackgroundingPersistsVoluntaryNoteBeforeTermination() {
        var app = launch("testReport")
        XCTAssertTrue(app.navigationBars["Test Report"].waitForExistence(timeout: 2))
        resetReport(in: app)
        let videoApp = app.textFields["report.videoApp"]
        reveal(videoApp, in: app)
        replaceText(in: videoApp, with: "Apple TV")
        XCTAssertTrue(waitForValue("Apple TV", in: videoApp))
        XCTAssertTrue(app.keyboards.firstMatch.exists)

        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertTrue(springboard.wait(for: .runningForeground, timeout: 2))
        app.terminate()

        app = launch("testReport")
        let persistedVideoApp = app.textFields["report.videoApp"]
        reveal(persistedVideoApp, in: app)
        XCTAssertEqual(persistedVideoApp.value as? String, "Apple TV")
    }

    func testMainRemoteKeepsReportControlsOutOfItsHierarchy() {
        let app = launch("connected")
        XCTAssertTrue(app.descendants(matching: .any)["remote.trackpad"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.buttons["report.share"].exists)
        XCTAssertFalse(app.buttons["report.reset"].exists)
        XCTAssertFalse(app.staticTexts["diagnostics.preview"].exists)
        XCTAssertFalse(app.buttons["diagnostics.share"].exists)
        XCTAssertFalse(app.buttons["diagnostics.clear"].exists)
    }

    func testCompatibilityHasIndependentHomeAndDragRows() {
        let app = launch("compatibilityMixed")
        XCTAssertTrue(app.buttons["compatibility.home.passed"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["compatibility.drag.passed"].exists)
        XCTAssertEqual(app.buttons["compatibility.home.passed"].label, "Mark Home as worked")
        XCTAssertEqual(app.buttons["compatibility.drag.passed"].label, "Mark Drag as worked")
    }

    func testConnectedControlsRemainHittable() {
        let app = launch("connected")
        XCTAssertTrue(app.descendants(matching: .any)["remote.trackpad"].waitForExistence(timeout: 2))
        XCTAssertTrue(app.buttons["remote.control.back"].isHittable)
        XCTAssertTrue(app.buttons["remote.control.home"].isHittable)
        XCTAssertTrue(app.buttons["remote.control.playPause"].isHittable)
    }

}
