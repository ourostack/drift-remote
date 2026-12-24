import Foundation

/// One key going down and coming back up: the report that presses it and the one that lets it go.
enum HIDPress: Equatable, Sendable {
    /// A key on the keyboard page (0x07), with the modifiers held while it goes down.
    case keyboard(modifiers: UInt8, usage: UInt8)
    /// A key on the consumer page (0x0C).
    case consumer(UInt16)

    var data: Data {
        switch self {
        case let .keyboard(modifiers, usage): Data([modifiers, 0, usage, 0, 0, 0, 0, 0])
        case let .consumer(usage): Data([UInt8(usage & 0xFF), UInt8(usage >> 8)])
        }
    }

    var neutral: Data {
        switch self {
        case .keyboard: HIDReport.keyboardNeutral.data
        case .consumer: HIDReport.consumerNeutral.data
        }
    }
}

/// The remote's own keys. This is the one table of what each sends and whether the app offers it: change a code, or
/// take a control away, here. The codes are the ones Apple's Accessory Design Guidelines (R32, tables 14-1 to 14-3)
/// list for keyboards, so none needs a new report map. The simulator can't show what an iPad does with them; the
/// two-device list in docs/testing.md says which have been tried.
enum RemoteKey: String, CaseIterable, Sendable {
    case back
    case home
    case playPause
    case volumeDown
    case volumeUp
    case screenOff
    case showKeyboard

    var press: HIDPress {
        switch self {
        case .back: .keyboard(modifiers: 0, usage: 0x29) // Escape
        case .home: .consumer(0x40) // Menu: Apple's "Home Button"
        case .playPause: .consumer(0xCD)
        case .volumeDown: .consumer(0xEA)
        case .volumeUp: .consumer(0xE9)
        case .screenOff: .consumer(0x30) // Power: Apple's "Lock"
        case .showKeyboard: .consumer(0x1AE) // AL Keyboard Layout: Apple's "Toggle Onscreen Keyboard"
        }
    }

    /// False takes the control off every screen.
    var isOffered: Bool { true }

    var capability: RemoteCapability {
        switch self {
        case .back: .back
        case .home: .home
        case .playPause: .playPause
        case .volumeDown, .volumeUp: .volume
        case .screenOff: .screenOff
        case .showKeyboard: .showKeyboard
        }
    }
}
