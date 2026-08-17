import SwiftUI

@main
struct DriftRemoteApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var coordinator = RemoteCoordinator()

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
