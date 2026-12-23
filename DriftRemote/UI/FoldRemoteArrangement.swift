import CoreGraphics
import OuroHX

/// Where the remote's parts go for the way the device is held. Every iPhone and iPad is one remote. An iPhone Duo is
/// one remote on its cover screen, and two panes either side of the fold when open, so nothing to touch or read sits
/// on the crease. Pure, so every pose is unit tested; `RemoteView` draws it.
enum FoldRemoteArrangement: Equatable {
    /// One remote: status, trackpad, buttons. `fills` gives it the whole width (the Duo's cover screen).
    case column(fills: Bool)
    /// Open wide, the fold upright: status and buttons on the leading page, the trackpad on the trailing page.
    case book(leading: CGRect, fold: CGRect, trailing: CGRect)
    /// Open tall, the fold across: status on the upper half (the one that stands when the Duo is half open on a
    /// table), trackpad and buttons on the lower half, which lies flat like a laptop's.
    case tabletop(upper: CGRect, fold: CGRect, lower: CGRect)

    var hasPanes: Bool {
        if case .column = self { false } else { true }
    }

    /// The band neither pane may enter; nil for one remote.
    var fold: CGRect? {
        switch self {
        case .column: nil
        case let .book(_, fold, _), let .tabletop(_, fold, _): fold
        }
    }

    static func resolve(size: CGSize, posture: OuroFoldPosture, hinge: OuroHinge) -> FoldRemoteArrangement {
        switch posture {
        case .closed:
            return .column(fills: true)
        case let .book(split):
            return .book(leading: split.first, fold: split.fold, trailing: split.second)
        case let .tabletop(split):
            return .tabletop(upper: split.first, fold: split.fold, lower: split.second)
        case .single:
            // Ouro HX 1.13 keeps a tall Duo that is open flat, or barely open, as one page, as a reader wants. A
            // remote's trackpad would then lie across the crease, so the halves split at the middle, where the Duo
            // folds. Ouro HX 1.14's `Rules.flatFoldSplits` does this from the reported fold; use it once released.
            guard hinge != .none, hinge != .closed, size.height > size.width else { return .column(fills: false) }
            let margin = CGFloat(OuroFoldPosture.Rules.standard.foldMargin)
            let half = size.height / 2 - margin
            guard half >= CGFloat(OuroFoldPosture.Rules.standard.minimumPaneLength) else { return .column(fills: false) }
            return .tabletop(
                upper: CGRect(x: 0, y: 0, width: size.width, height: half),
                fold: CGRect(x: 0, y: half, width: size.width, height: margin * 2),
                lower: CGRect(x: 0, y: half + margin * 2, width: size.width, height: half)
            )
        }
    }
}
