import Foundation

/// When the phone goes dark, and how long it stays ready, counted from the last touch. Time comes in from outside, so
/// a whole night is tested in a moment.
struct NightWatch: Equatable {
    /// A lit phone in a dark room is the problem; long enough to find the next button without it going out.
    static let dimsAfter: TimeInterval = 30
    /// Longer than most films, and short enough that the phone isn't held awake till morning.
    static let readyWhileConnected: TimeInterval = 3 * 60 * 60
    /// Long enough to walk over to the iPad and set it up.
    static let readyWhileWaiting: TimeInterval = 10 * 60

    var lastTouch: Date

    func isDark(at now: Date, canDim: Bool) -> Bool {
        canDim && now.timeIntervalSince(lastTouch) >= Self.dimsAfter
    }

    func staysReady(at now: Date, connected: Bool) -> Bool {
        now.timeIntervalSince(lastTouch) < (connected ? Self.readyWhileConnected : Self.readyWhileWaiting)
    }

    /// How long until either answer could change; nil when nothing more will happen without a touch.
    func nextChange(after now: Date, connected: Bool) -> TimeInterval? {
        let quiet = now.timeIntervalSince(lastTouch)
        return [Self.dimsAfter, Self.readyWhileWaiting, Self.readyWhileConnected]
            .filter { connected || $0 != Self.readyWhileConnected }
            .map { $0 - quiet }
            .first { $0 > 0 }
    }
}
