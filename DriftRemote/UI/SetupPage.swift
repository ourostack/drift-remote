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
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if posture == .single || posture == .closed, session.kind != .readyToPair {
                        Moon(lit: session.kind == .permissionPrimer, size: 96)
                            .padding(.vertical, 14)
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text(coordinator.setupTitle)
                            .font(.driftRounded(.largeTitle, weight: .bold))
                            .foregroundStyle(DriftStyle.words)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("setup.title")
                        HStack(spacing: 10) {
                            if session.kind == .readyToPair, !coordinator.offersDevices { ProgressView().tint(DriftStyle.moonlight).accessibilityHidden(true) }
                            Text(coordinator.setupDetail)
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
                        OuroButton("Help", systemImage: "questionmark.circle", variant: .outline, shape: .pill, action: showHelp)
                            .accessibilityIdentifier("setup.help")
                    case .permissionDenied:
                        OuroButton("Open Settings", size: .lg, fullWidth: true) {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                        .accessibilityIdentifier("setup.settings")
                    case .hidServiceRejected, .unsupportedHardware:
                        OuroButton("Help", systemImage: "questionmark.circle", variant: .outline, shape: .pill, action: showHelp)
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

    private var name: String { coordinator.selectedTarget.label }
    private let assistiveTouch = "On the iPhone, open Settings, Accessibility, Touch, and turn on AssistiveTouch."

    private var steps: [String] {
        ["Wake and unlock the \(name). If its name shows up here, tap it."]
            + (coordinator.selectedTarget == .iphone ? [assistiveTouch] : [])
            + ["No name? On the \(name), open Settings, Bluetooth, and tap Drift Remote."]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            OuroSegmentedControl("What are you controlling?", selection: $coordinator.selectedTarget, fullWidth: true,
                                 items: TargetKind.allCases.map { OuroSegment($0.label, value: $0) })
                .accessibilityIdentifier("setup.target")
            if coordinator.offersDevices {
                NearbyDevices(coordinator: coordinator, most: 4)
                if case .noAnswer = coordinator.shownAttempt {
                    quiet("On the \(name), open Settings, Bluetooth, and leave it open. Then tap its name here again.")
                }
                if coordinator.selectedTarget == .iphone { quiet(assistiveTouch) }
                quiet("Not yours? On your \(name), open Settings, Bluetooth, and tap Drift Remote.")
            } else {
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
                quiet("Not in that list either? That can happen when both use the same Apple Account. Keep both awake: it may still connect by itself in a few minutes. Turning the \(name)’s Bluetooth off and on may help.")
            }
        }
    }

    private func quiet(_ words: String) -> some View {
        Text(words)
            .font(.driftRounded(.body))
            .foregroundStyle(DriftStyle.quietWords)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The devices Drift can start a connection to, by name.
struct NearbyDevices: View {
    @ObservedObject var coordinator: RemoteCoordinator
    let most: Int

    var body: some View {
        VStack(spacing: 10) {
            ForEach(coordinator.nearby.prefix(most)) { device in
                OuroButton(
                    device.name,
                    systemImage: device.name.localizedCaseInsensitiveContains("iPhone") ? "iphone" : "ipad",
                    size: .lg,
                    fullWidth: true,
                    loading: coordinator.attempt == .trying(device.id),
                    loadingLabel: "Connecting to \(device.name)"
                ) { coordinator.connect(to: device) }
                    .accessibilityHint("Connects to it")
                    .accessibilityIdentifier("nearby.device")
            }
        }
    }
}
