import CoreGraphics
import OuroHX

/// How the remote uses the room it has, on every iPhone, iPad and pane of an open iPhone Duo. Pure, so every shape is
/// unit tested.
struct RemoteLayout: Equatable {
    /// The buttons stand beside the trackpad where the room is wide, and under it where it's tall.
    let beside: Bool
    /// The most the remote may take; a big screen keeps it in reach of two hands.
    let maxWidth: CGFloat
    /// How wide the buttons are when they stand beside the trackpad.
    let panelWidth: CGFloat
    let topRow: CGFloat
    let bottomRow: CGFloat
    /// False when the keyboard leaves no room for a trackpad worth having.
    let showsTrackpad: Bool

    static let smallestButton: CGFloat = 60

    init(size: CGSize, typing: Bool = false) {
        beside = size.width > size.height && size.width >= 560 && !typing
        maxWidth = beside ? 1180 : 760
        panelWidth = min(440, max(264, min(size.width, maxWidth) * 0.44))
        let share = beside ? min(116, (size.height - 90) / 2) : size.height * 0.095
        topRow = min(max(share, Self.smallestButton), 104)
        bottomRow = topRow + (beside ? 0 : 10)
        showsTrackpad = !typing || size.height >= 250
    }

    /// The Duo's fold always parts the remote, open flat included, so nothing to touch lies on the crease.
    static let foldRules: OuroFoldPosture.Rules = {
        var rules = OuroFoldPosture.Rules()
        rules.flatFoldSplits = true
        return rules
    }()
}
