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
                    .frame(height: 54)

                    if !compact { Spacer().frame(height: 16) } else { Spacer().frame(height: 8) }

                    TrackpadView(coordinator: coordinator)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .frame(minHeight: compact ? 128 : (UIDevice.current.userInterfaceIdiom == .pad ? 470 : 320))

                    Spacer().frame(height: compact ? 12 : 24)

                    ControlRow(coordinator: coordinator, compact: compact)
                        .frame(height: compact ? 56 : 64)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, compact ? 8 : 16)
                .frame(maxWidth: 420, maxHeight: UIDevice.current.userInterfaceIdiom == .pad ? 820 : .infinity)
                .shadow(color: .black.opacity(0.28), radius: 24, y: 12)
            }
        }
        .overlay(alignment: .topLeading) {
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityIdentifier("remote.root")
                .accessibilityValue(coordinator.session.fixtureName)
        }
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
                    .font(.driftRounded(.headline, weight: .semibold))
                    .foregroundStyle(DriftStyle.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityIdentifier("remote.status.title")
                if !compact || session.isConnected {
                    Text(compact ? "Tap to click • Hold to drag" : session.detail)
                        .font(.driftRounded(.caption))
                        .foregroundStyle(DriftStyle.textSecondary)
                        .lineLimit(compact ? 1 : 2)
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
            .accessibilityLabel("Connection help")
        }
    }
}

private struct TrackpadView: View {
    @ObservedObject var coordinator: RemoteCoordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var engine = TrackpadInteractionEngine()
    @State private var touchActive = false
    @State private var beganAt = ContinuousClock.now
    @State private var holdTask: Task<Void, Never>?
    @State private var generation: UInt = 0
    @State private var trace: [String] = []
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
                    }
                }

                #if DEBUG
                Color.clear
                    .frame(width: 1, height: 1)
                    .accessibilityElement()
                    .accessibilityIdentifier("remote.trackpad.trace")
                    .accessibilityValue(trace.joined(separator: "|"))
                #endif
            }
            .contentShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in handleChanged(value.location) }
                    .onEnded { _ in handleEnded() }
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("remote.trackpad")
            .accessibilityLabel("Trackpad")
            .accessibilityHint("Glide to move the pointer. Tap to click. Hold to drag.")
            .accessibilityAddTraits(.allowsDirectInteraction)
        }
        .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { cancelInteraction(traceEvent: "cancel") }
        }
        .onDisappear { cancelInteraction(traceEvent: "disappear") }
    }

    private func handleChanged(_ location: CGPoint) {
        glowPoint = location
        guard coordinator.session.isConnected else { return }
        if !touchActive {
            touchActive = true
            beganAt = .now
            generation &+= 1
            engine.begin(at: location)
            appendTrace("begin")
            scheduleHold(for: generation)
            return
        }
        let intents = engine.move(to: location)
        if intents.contains(where: { if case .motion = $0 { true } else { false } }) { holdTask?.cancel() }
        process(intents)
    }

    private func handleEnded() {
        generation &+= 1
        holdTask?.cancel()
        defer {
            holdTask = nil
            touchActive = false
            withAnimation(.easeOut(duration: 0.18)) { glowPoint = nil }
        }
        guard coordinator.session.isConnected, touchActive else {
            _ = engine.cancel()
            coordinator.unavailableTrackpadTap()
            return
        }
        process(engine.end(elapsed: elapsedSeconds()))
    }

    private func scheduleHold(for scheduledGeneration: UInt) {
        holdTask?.cancel()
        holdTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            guard touchActive, generation == scheduledGeneration, coordinator.session.isConnected else { return }
            process(engine.hold(elapsed: elapsedSeconds()))
        }
    }

    private func process(_ intents: [TrackpadInteractionIntent]) {
        for intent in intents {
            switch intent {
            case let .motion(delta):
                appendTrace("motion")
                coordinator.sendMotion(delta)
            case .beginDrag:
                appendTrace("beginDrag")
                let accepted = coordinator.beginDrag()
                engine.resolveDragStart(accepted: accepted)
                if accepted {
                    scheduleFixtureCancellationIfRequested(for: generation)
                } else {
                    appendTrace("rejectedDrag")
                }
            case let .dragMotion(delta):
                appendTrace("dragMotion")
                coordinator.sendDragMotion(delta)
            case .click:
                appendTrace("click")
                coordinator.perform(.click)
            case .endDrag:
                appendTrace("endDrag")
                coordinator.endDrag()
            }
        }
    }

    private func cancelInteraction(traceEvent: String) {
        generation &+= 1
        holdTask?.cancel()
        holdTask = nil
        let wasActive = touchActive
        process(engine.cancel())
        coordinator.cancelTrackpadInteraction()
        touchActive = false
        if wasActive { appendTrace(traceEvent) }
        withAnimation(.easeOut(duration: 0.18)) { glowPoint = nil }
    }

    private func elapsedSeconds() -> TimeInterval {
        let elapsed = beganAt.duration(to: .now)
        return Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
    }

    private func appendTrace(_ event: String) {
        guard trace.last != event else { return }
        trace.append(event)
    }

    private func scheduleFixtureCancellationIfRequested(for scheduledGeneration: UInt) {
        #if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("-drift-auto-cancel-active-drag") else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(100))
            guard touchActive, generation == scheduledGeneration else { return }
            cancelInteraction(traceEvent: "cancel")
        }
        #endif
    }
}

private struct ControlRow: View {
    @ObservedObject var coordinator: RemoteCoordinator
    let compact: Bool

    var body: some View {
        HStack(spacing: 28) {
            RemoteControlButton(symbol: "arrow.uturn.backward", action: .back, compact: compact, coordinator: coordinator)
            RemoteControlButton(symbol: "circle.grid.2x2.fill", action: .home, compact: compact, coordinator: coordinator)
            RemoteControlButton(symbol: "playpause.fill", action: .playPause, compact: compact, coordinator: coordinator)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct RemoteControlButton: View {
    let symbol: String
    let action: RemoteAction
    let compact: Bool
    @ObservedObject var coordinator: RemoteCoordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressed = false

    private var availability: ActionAvailability { coordinator.session.availability(for: action.capability) }

    var body: some View {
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
        .accessibilityIdentifier(controlIdentifier)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint(accessibilityHint)
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityLabel: String {
        switch action {
        case .back: "Back, Beta"
        case .home: "Home, Beta"
        case .playPause: "Play or pause, Beta"
        case .click: "Click"
        }
    }

    private var controlIdentifier: String {
        switch action {
        case .back: "remote.control.back"
        case .home: "remote.control.home"
        case .playPause: "remote.control.playPause"
        case .click: "remote.control.click"
        }
    }

    private var accessibilityHint: String {
        switch action {
        case .back: "Sends Escape to the other device."
        case .home: "Sends the standard Home command to the other device."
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
