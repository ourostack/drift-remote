import XCTest
@testable import DriftRemote

final class KeyStrokeTests: XCTestCase {
    func testLettersNumbersAndSymbolsAreTheirKeysOnAUSKeyboard() {
        let expected: [(Character, UInt8, UInt8)] = [
            ("a", 0, 0x04), ("z", 0, 0x1D), ("A", 2, 0x04), ("Z", 2, 0x1D),
            ("1", 0, 0x1E), ("9", 0, 0x26), ("0", 0, 0x27), ("!", 2, 0x1E), (")", 2, 0x27),
            (" ", 0, 0x2C), ("-", 0, 0x2D), ("+", 2, 0x2E), ("'", 0, 0x34), ("\"", 2, 0x34), ("?", 2, 0x38), ("~", 2, 0x35),
        ]
        for (character, modifiers, usage) in expected {
            XCTAssertEqual(KeyStroke.press(for: character), .keyboard(modifiers: modifiers, usage: usage), String(character))
        }
        XCTAssertEqual(KeyStroke.returnKey.data, Data([0, 0, 0x28, 0, 0, 0, 0, 0]))
        XCTAssertEqual(KeyStroke.deleteBackward.data, Data([0, 0, 0x2A, 0, 0, 0, 0, 0]))
    }

    func testEveryPrintableASCIICharacterHasItsOwnKeyAndNothingElseDoes() {
        let printable = (0x20...0x7E).map { Character(UnicodeScalar($0)) }
        let presses = printable.compactMap(KeyStroke.press)
        XCTAssertEqual(presses.count, 95)
        XCTAssertEqual(Set(presses.map(\.data)).count, 95)
        for character in ["é", "’", "“", "🌙", "ß", "\t"] as [Character] { XCTAssertNil(KeyStroke.press(for: character)) }
    }
}
