import SwiftUI
import UIKit

struct RemoteView: View {
    @ObservedObject var coordinator: RemoteCoordinator
    @Environment(\.openURL) private var openURL
    @State private var pairingHelp = false
    @State private var compatibility = false

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.height < 620
            ZStack {
                LinearGradient(
                    stops: [
                        .init(color: DriftStyle.backgroundLift, location: 0),
                        .init(color: DriftStyle.background, location: 0.6)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                VStack(spacing: 0) {
                    StatusHeader(
                        session: coordinator.session,
                        compact: compact,
                        helpEmphasized: coordinator.session.kind == .lookingLonger,
                        helpAction: { pairingHelp = true }
                    )
                    .frame(height: 44)

                    if !compact { Spacer().frame(height: 16) } else { Spacer().frame(height: 8) }

                    TrackpadView(coordinator: coordinator)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .frame(minHeight: compact ? 128 : (UIDevice.current.userInterfaceIdiom == .pad ? 470 : 320))

                    Spacer().frame(height: compact ? 12 : 24)

                    ControlRow(coordinator: coordinator, compact: compact)
                        .frame(height: (compact ? 56 : 64) + 16)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, compact ? 8 : 16)
                .frame(maxWidth: 420, maxHeight: UIDevice.current.userInterfaceIdiom == .pad ? 820 : .infinity)
                .shadow(color: .black.opacity(0.28), radius: 24, y: 12)
            }
        }
        .accessibilityIdentifier("remote.root")
        .accessibilityValue(coordinator.session.fixtureName)
        .sheet(isPresented: $pairingHelp) {
            PairingHelpView(
                target: $coordinator.selectedTarget,
                onCompatibility: { compatibility = true }
            )
            .presentationCornerRadius(30)
        }
        .sheet(isPresented: $compatibility) {
            CompatibilityView(coordinator: coordinator)
                .presentationCornerRadius(30)
        }
        .onAppear {
            pairingHelp = coordinator.opensPairingHelpInitially
            compatibility = coordinator.opensCompatibilityInitially
        }
    }
}

private struct StatusHeader: View {
    let session: RemoteSession
    let compact: Bool
    let helpEmphasized: Bool
    let helpAction: () -> Void

    private var statusColor: Color {
        switch session.kind {
        case .connected: DriftStyle.connected
        case .bluetoothOff, .permissionDenied, .unsupportedHardware, .hidServiceRejected: DriftStyle.error
        case .readyToPair, .lookingLonger: DriftStyle.warning
        default: DriftStyle.textSecondary
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(statusColor)
                .frame(width: 9, height: 9)
                .overlay(Circle().stroke(statusColor.opacity(0.2), lineWidth: 7))
                .padding(.leading, 4)

            VStack(alignment: .leading, spacing: 2) {
                Text(session.title)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(DriftStyle.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityIdentifier("remote.status.title")
                if !compact {
                    Text(session.detail)
                        .font(.system(size: 13, design: .rounded))
                        .foregroundStyle(DriftStyle.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .accessibilityIdentifier("remote.status.detail")
                }
            }
            Spacer(minLength: 8)
            Button(action: helpAction) {
                Image(systemName: "questionmark")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(helpEmphasized ? DriftStyle.background : DriftStyle.textPrimary)
                    .frame(width: 44, height: 44)
                    .background(helpEmphasized ? DriftStyle.warning : DriftStyle.surface)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(DriftStyle.stroke, lineWidth: 1))
            }
            .accessibilityIdentifier("remote.help")
            .accessibilityLabel("Pairing help")
        }
    }
}

private struct TrackpadView: View {
    @ObservedObject var coordinator: RemoteCoordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var touchStart: CGPoint?
    @State private var previous: CGPoint?
    @State private var beganAt = ContinuousClock.now
    @State private var maximumTravel: CGFloat = 0
    @State private var dragging = false
    @State private var glowPoint: CGPoint?

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                RoundedRectangle(cornerRadius: 36, style: .continuous)
                    .fill(DriftStyle.surface)
                if coordinator.session.isConnected, !reduceMotion, let glowPoint {
                    RadialGradient(colors: [DriftStyle.accent.opacity(0.10), .clear], center: .center, startRadius: 0, endRadius: 50)
                        .frame(width: 100, height: 100)
                        .position(glowPoint)
                        .allowsHitTesting(false)
                }
                RoundedRectangle(cornerRadius: 36, style: .continuous)
                    .stroke(DriftStyle.stroke, lineWidth: 1)

                VStack(spacing: 12) {
                    if coordinator.session.kind == .permissionPrimer {
                        Image(systemName: "wave.3.right")
                            .font(.system(size: 28, weight: .medium))
                            .foregroundStyle(DriftStyle.accent)
                        Button("Continue") { coordinator.continuePermission() }
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundStyle(DriftStyle.background)
                            .padding(.horizontal, 24)
                            .frame(height: 48)
                            .background(DriftStyle.textPrimary)
                            .clipShape(Capsule())
                            .accessibilityIdentifier("permission.continue")
                    } else if coordinator.session.kind == .bluetoothOff || coordinator.session.kind == .permissionDenied {
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(DriftStyle.textPrimary)
                        .padding(.horizontal, 24)
                        .frame(height: 48)
                        .background(DriftStyle.surfacePressed)
                        .clipShape(Capsule())
                        .accessibilityIdentifier("permission.openSettings")
                    } else if coordinator.session.isConnected {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 20, weight: .medium))
                            .foregroundStyle(DriftStyle.textSecondary.opacity(0.72))
                        Text("Glide • Tap")
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(DriftStyle.textSecondary.opacity(0.8))
                    }
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in handleChanged(value.location) }
                    .onEnded { _ in handleEnded() }
            )
            .accessibilityIdentifier("remote.trackpad")
            .accessibilityLabel("Trackpad")
            .accessibilityHint("Glide to move the pointer. Tap to click.")
            .accessibilityAddTraits(.allowsDirectInteraction)
        }
        .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
    }

    private func handleChanged(_ location: CGPoint) {
        glowPoint = location
        guard coordinator.session.isConnected else { return }
        if touchStart == nil {
            touchStart = location
            previous = location
            beganAt = .now
            maximumTravel = 0
            dragging = false
            return
        }
        guard let start = touchStart, let prior = previous else { return }
        let travel = hypot(location.x - start.x, location.y - start.y)
        maximumTravel = max(maximumTravel, travel)
        if !dragging, travel > 8 {
            dragging = true
            coordinator.sendMotion(CGVector(dx: location.x - start.x, dy: location.y - start.y))
        } else if dragging {
            coordinator.sendMotion(CGVector(dx: location.x - prior.x, dy: location.y - prior.y))
        }
        previous = location
    }

    private func handleEnded() {
        defer {
            touchStart = nil
            previous = nil
            dragging = false
            maximumTravel = 0
            coordinator.endGesture()
            withAnimation(.easeOut(duration: 0.18)) { glowPoint = nil }
        }
        guard coordinator.session.isConnected else {
            coordinator.unavailableTrackpadTap()
            return
        }
        let elapsed = beganAt.duration(to: .now)
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        if GestureClassifier.classify(maximumTravel: maximumTravel, elapsed: seconds) == .tap {
            coordinator.perform(.click)
        }
    }
}

private struct ControlRow: View {
    @ObservedObject var coordinator: RemoteCoordinator
    let compact: Bool

    var body: some View {
        HStack(spacing: 28) {
            RemoteControlButton(title: "Back", symbol: "arrow.uturn.backward", action: .back, compact: compact, coordinator: coordinator)
            RemoteControlButton(title: "Home", symbol: "circle.grid.2x2.fill", action: .home, compact: compact, coordinator: coordinator)
            RemoteControlButton(title: "Play/Pause", symbol: "playpause.fill", action: .playPause, compact: compact, coordinator: coordinator)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct RemoteControlButton: View {
    let title: String
    let symbol: String
    let action: RemoteAction
    let compact: Bool
    @ObservedObject var coordinator: RemoteCoordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressed = false

    private var availability: ActionAvailability { coordinator.session.availability(for: action.capability) }

    var body: some View {
        VStack(spacing: 4) {
            Button {
                coordinator.perform(action)
            } label: {
                Image(systemName: symbol)
                    .font(.system(size: compact ? 20 : 22, weight: .semibold))
                    .foregroundStyle(availability == .available ? DriftStyle.textPrimary : DriftStyle.textSecondary.opacity(0.42))
                    .frame(width: compact ? 56 : 64, height: compact ? 56 : 64)
                    .background(pressed ? DriftStyle.surfacePressed : DriftStyle.surface)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(DriftStyle.stroke, lineWidth: 1))
                    .scaleEffect(reduceMotion ? 1 : (pressed ? 0.96 : 1))
                    .opacity(reduceMotion && pressed ? 0.82 : 1)
            }
            .buttonStyle(PressTrackingStyle(isPressed: $pressed, reduceMotion: reduceMotion))
            .accessibilityIdentifier("remote.control.\(action.capability.rawValue)")
            .accessibilityLabel(accessibilityLabel)
            .accessibilityHint(accessibilityHint)
            .accessibilityValue(accessibilityValue)

            Text("Beta")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(availability == .available ? DriftStyle.textSecondary : DriftStyle.textSecondary.opacity(0.42))
                .frame(height: 16)
                .lineLimit(1)
        }
    }

    private var accessibilityLabel: String {
        switch action {
        case .back: "Back, Beta"
        case .home: "Home, Beta"
        case .playPause: "Play or pause, Beta"
        case .click: "Click"
        }
    }

    private var accessibilityHint: String {
        switch action {
        case .back: "Sends Escape to the other device."
        case .home: "Sends Command H to the other device."
        case .playPause: "Sends the standard play pause command."
        case .click: "Clicks on the other device."
        }
    }

    private var accessibilityValue: String {
        switch availability {
        case .available: "Available"
        case .notConnected: "Not connected"
        case .unavailableDevice: "Not available from this device"
        case .unavailableBoot: "Not available in Boot Mode"
        }
    }
}

private struct PressTrackingStyle: ButtonStyle {
    @Binding var isPressed: Bool
    let reduceMotion: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, value in
                withAnimation(reduceMotion ? .linear(duration: 0.10) : .easeOut(duration: 0.12)) {
                    isPressed = value
                }
            }
    }
}
