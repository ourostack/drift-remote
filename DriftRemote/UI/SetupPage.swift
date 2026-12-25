import OuroHX
import SwiftUI
import UIKit

/// Everything before the remote is ready: asking for Bluetooth, the steps on the other device, and what's
/// wrong when something is.
struct SetupPage: View {
    @ObservedObject var coordinator: RemoteCoordinator
    let showHelp: () -> Void
    @Environment(\.ouroFoldPosture) private var posture

    var body: some View {
        let session = coordinator.session
        let target = coordinator.selectedTarget
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if posture == .single || posture == .closed, session.kind != .readyToPair {
                        Moon(lit: session.kind == .permissionPrimer, size: 96)
                            .padding(.vertical, 14)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text(session.title(for: target))
                            .font(.driftRounded(.largeTitle, weight: .bold))
                            .foregroundStyle(DriftStyle.words)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("setup.title")
                        HStack(spacing: 10) {
                            if session.kind == .readyToPair { ProgressView().tint(DriftStyle.moonlight).accessibilityHidden(true) }
                            Text(session.detail(for: target))
                                .font(.driftRounded(.title3))
                                .foregroundStyle(DriftStyle.quietWords)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)

                    switch session.kind {
                    case .permissionPrimer:
                        OuroButton("Continue", size: .lg, fullWidth: true) { coordinator.continuePermission() }
                            .accessibilityIdentifier("permission.continue")
                    case .readyToPair:
                        ConnectSteps(coordinator: coordinator)
                        OuroButton("Help", systemImage: "questionmark.circle", variant: .soft, shape: .pill, action: showHelp)
                            .accessibilityIdentifier("setup.help")
                    case .permissionDenied:
                        OuroButton("Open Settings", size: .lg, fullWidth: true) {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                        .accessibilityIdentifier("setup.settings")
                    case .hidServiceRejected, .unsupportedHardware:
                        OuroButton("Help", systemImage: "questionmark.circle", variant: .soft, shape: .pill, action: showHelp)
                            .accessibilityIdentifier("setup.help")
                    default:
                        EmptyView()
                    }
                }
                .padding(24)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .center)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// What to do on the other device. The first setup shows them, and Help keeps them.
struct ConnectSteps: View {
    @ObservedObject var coordinator: RemoteCoordinator

    private var steps: [String] {
        let name = coordinator.selectedTarget.label
        return ["Wake and unlock the \(name). It may connect by itself."]
            + (coordinator.selectedTarget == .iphone ? ["On it, open Settings, Accessibility, Touch, and turn on AssistiveTouch."] : [])
            + ["On the \(name), open Settings, Bluetooth, and tap Drift Remote."]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            OuroSegmentedControl("What are you controlling?", selection: $coordinator.selectedTarget, fullWidth: true,
                                 items: TargetKind.allCases.map { OuroSegment($0.label, value: $0) })
                .accessibilityIdentifier("setup.target")
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text("\(index + 1)")
                        .font(.driftRounded(.title2, weight: .bold))
                        .foregroundStyle(DriftStyle.moonlight)
                        .frame(minWidth: 22, alignment: .leading)
                    Text(step)
                        .font(.driftRounded(.title3, weight: .medium))
                        .foregroundStyle(DriftStyle.words)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
            Text("Not in the list? Keep Drift open here, and turn the \(coordinator.selectedTarget.label)’s Bluetooth off and on.")
                .font(.driftRounded(.subheadline))
                .foregroundStyle(DriftStyle.quietWords)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
