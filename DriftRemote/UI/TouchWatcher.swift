import SwiftUI
import UIKit

/// Hears every touch in the app's window, sheets included, and takes none of them.
struct TouchWatcher: UIViewRepresentable {
    let touched: () -> Void

    func makeUIView(context: Context) -> Host {
        let host = Host()
        host.watcher.touched = touched
        host.isUserInteractionEnabled = false
        return host
    }

    func updateUIView(_ host: Host, context: Context) { host.watcher.touched = touched }

    final class Host: UIView {
        let watcher = Watcher(target: nil, action: nil)

        override func willMove(toWindow next: UIWindow?) {
            window?.removeGestureRecognizer(watcher)
            next?.addGestureRecognizer(watcher)
        }
    }

    final class Watcher: UIGestureRecognizer, UIGestureRecognizerDelegate {
        var touched: () -> Void = {}

        override init(target: Any?, action: Selector?) {
            super.init(target: target, action: action)
            cancelsTouchesInView = false
            delaysTouchesEnded = false
            delegate = self
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            touched()
            state = .failed
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}
