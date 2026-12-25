import XCTest

extension XCUIApplication {
    /// iOS covers its keyboard with a tip about sliding to type the first time it comes up on a new device, which a
    /// fresh simulator always is. Put it away, so the pictures show the keyboard.
    @MainActor
    func putKeyboardTipAway() {
        guard keyboards.firstMatch.waitForExistence(timeout: 10) else { return }
        let tip = buttons["Continue"].firstMatch
        if tip.waitForExistence(timeout: 2), tip.isHittable { tip.tap() }
    }
}
