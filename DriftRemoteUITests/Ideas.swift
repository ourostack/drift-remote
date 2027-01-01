import XCTest

/// "Got an idea?", for the tests that open it from Help.
@MainActor
extension XCUIApplication {
    /// Where an idea is written.
    var ideasPaper: XCUIElement {
        let kinds = [XCUIElement.ElementType.textField.rawValue, XCUIElement.ElementType.textView.rawValue]
        return descendants(matching: .any).matching(NSPredicate(format: "label == 'Your idea' AND elementType IN %@", kinds)).firstMatch
    }

    func openIdeas(file: StaticString = #filePath, line: UInt = #line) {
        let row = buttons.matching(NSPredicate(format: "label CONTAINS 'Got an idea?'")).firstMatch
        for _ in 0..<6 where !row.isHittable { swipeUp() }
        row.tap()
        XCTAssertTrue(ideasPaper.waitForExistence(timeout: 30), "the ideas should open", file: file, line: line)
    }

    func closeIdeas(file: StaticString = #filePath, line: UInt = #line) {
        buttons["Close"].firstMatch.tap()
        XCTAssertTrue(ideasPaper.waitForNonExistence(timeout: 30), "the ideas should close", file: file, line: line)
    }
}
