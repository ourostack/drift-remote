import SwiftUI
import UIKit

@main
struct DriftRemoteApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var coordinator = RemoteCoordinator(hostLink: HostLink())

    var body: some Scene {
        WindowGroup {
            RemoteView(coordinator: coordinator)
                .preferredColorScheme(.dark)
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            coordinator.scenePhaseChanged(phase)
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Keyboards from other apps can read what's typed, and Drift promises nobody does.
    func application(_ application: UIApplication, shouldAllowExtensionPointIdentifier identifier: UIApplication.ExtensionPointIdentifier) -> Bool {
        identifier != .keyboard
    }
}
