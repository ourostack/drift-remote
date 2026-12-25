import Foundation

/// Characters as key presses on a US keyboard. A Bluetooth keyboard sends key positions, not letters, so what appears
/// depends on the layout the other device gives its hardware keyboards, and accents and emoji have no key at all.
enum KeyStroke {
    static let deleteBackward = HIDPress.keyboard(modifiers: 0, usage: 0x2A)
    static let returnKey = HIDPress.keyboard(modifiers: 0, usage: 0x28)

    private static let leftShift: UInt8 = 0x02

    static func press(for character: Character) -> HIDPress? {
        guard let usage = plain[character] else {
            return shifted[character].map { .keyboard(modifiers: leftShift, usage: $0) }
        }
        return .keyboard(modifiers: 0, usage: usage)
    }

    private static let plain: [Character: UInt8] = {
        var map: [Character: UInt8] = [:]
        for (index, letter) in "abcdefghijklmnopqrstuvwxyz".enumerated() { map[letter] = 0x04 + UInt8(index) }
        for (index, digit) in "1234567890".enumerated() { map[digit] = 0x1E + UInt8(index) }
        map[" "] = 0x2C
        for (key, usage) in symbols { map[key.plain] = usage }
        return map
    }()

    private static let shifted: [Character: UInt8] = {
        var map: [Character: UInt8] = [:]
        for (index, letter) in "ABCDEFGHIJKLMNOPQRSTUVWXYZ".enumerated() { map[letter] = 0x04 + UInt8(index) }
        for (index, symbol) in "!@#$%^&*()".enumerated() { map[symbol] = 0x1E + UInt8(index) }
        for (key, usage) in symbols { map[key.shifted] = usage }
        return map
    }()

    private static let symbols: [(key: (plain: Character, shifted: Character), usage: UInt8)] = [
        (("-", "_"), 0x2D), (("=", "+"), 0x2E), (("[", "{"), 0x2F), (("]", "}"), 0x30), (("\\", "|"), 0x31),
        ((";", ":"), 0x33), (("'", "\""), 0x34), (("`", "~"), 0x35), ((",", "<"), 0x36), ((".", ">"), 0x37),
        (("/", "?"), 0x38),
    ]
}

/// Typed keys waiting their turn. One goes at a time, and the next only once the remote says the last one has gone
/// down and come up, so nothing is dropped, doubled or out of order however fast it was typed. `clear` throws the
/// rest away: keys meant for one connection never reach the next.
struct TypingQueue: Equatable {
    private(set) var waiting: [HIDPress] = []

    var isEmpty: Bool { waiting.isEmpty }

    mutating func add(_ press: HIDPress) { waiting.append(press) }

    mutating func clear() { waiting.removeAll() }

    /// The next key, already out of the queue, so an answer that arrives while it's being sent can't send it twice.
    /// `putBack` returns it to the front if it was refused.
    mutating func takeNext() -> HIDPress? { waiting.isEmpty ? nil : waiting.removeFirst() }

    mutating func putBack(_ press: HIDPress) { waiting.insert(press, at: 0) }
}
