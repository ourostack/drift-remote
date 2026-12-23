import OuroHX
import SwiftUI
import UIKit

struct RemoteView: View {
    @ObservedObject var coordinator: RemoteCoordinator
    @Environment(\.openURL) private var openURL
    @State private var pairingHelp = false
    @State private var compatibility = false
    @State private var testReport = false
    @State private var diagnostics = false
    /// The open iPhone Duo: two panes either side of the fold, one of which Help takes over.
    @State private var foldPanes = false

    private var usesInspector: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    /// Help and Diagnostics open beside the remote instead of over it: in the iPad inspector column, or on one pane
    /// of the open iPhone Duo.
    private var opensBeside: Bool { usesInspector || foldPanes }

    private var besideShown: Bool { pairingHelp || diagnostics }

    /// Help or Diagnostics, whichever is open, in the iPad inspector column. Closing the column closes both.
    private var inspectorShown: Binding<Bool> {
        Binding(
            get: { besideShown },
            set: { shown in
                if !shown {
                    pairingHelp = false
                    diagnostics = false
                }
            }
        )
    }

    /// A sheet for Help or Diagnostics wherever they do not open beside the remote. Opening the iPhone Duo with the
    /// sheet up takes the sheet away and shows the same thing on a pane, so that dismissal must not close it: only a
    /// dismissal while the sheet is the way it is shown does.
    private func sheetShown(_ shown: Binding<Bool>) -> Binding<Bool> {
        Binding(
            get: { shown.wrappedValue && !opensBeside },
            set: { now in
                if now {
                    shown.wrappedValue = true
                } else if !opensBeside {
                    shown.wrappedValue = false
                }
            }
        )
    }

    var body: some View {
        OuroFoldReader { posture, hinge in
            GeometryReader { geometry in
                let arrangement = FoldRemoteArrangement.resolve(size: geometry.size, posture: posture, hinge: hinge)
                ZStack(alignment: .topLeading) {
                    LinearGradient(
                        stops: [
                            .init(color: DriftStyle.backgroundLift, location: 0),
                            .init(color: DriftStyle.background, location: 0.6)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .ignoresSafeArea()

                    switch arrangement {
                    case let .column(fills):
                        RemoteColumn(coordinator: coordinator, size: geometry.size, fills: fills, helpAction: { pairingHelp = true })
                            .frame(width: geometry.size.width, height: geometry.size.height)
                    case let .book(leading, _, trailing):
                        // Help takes the leading page and the whole remote moves to the trailing one, so the trackpad
                        // stays live beside the steps.
                        pane(leading) {
                            if besideShown {
                                besidePanel
                            } else {
                                BookControlsPage(coordinator: coordinator, helpAction: { pairingHelp = true })
                            }
                        }
                        pane(trailing) {
                            if besideShown {
                                RemoteColumn(coordinator: coordinator, size: trailing.size, fills: true, helpAction: { pairingHelp = true })
                            } else {
                                TrackpadView(coordinator: coordinator)
                                    .padding(FoldRemoteMetrics.panePadding)
                                    .shadow(color: .black.opacity(0.28), radius: 24, y: 12)
                            }
                        }
                    case let .tabletop(upper, _, lower):
                        // Everything to touch is on the lower half, which lies flat when the Duo stands half open;
                        // the upper half is for reading.
                        pane(upper) {
                            if besideShown {
                                besidePanel
                            } else {
                                StatusPane(
                                    session: coordinator.session,
                                    centred: true,
                                    helpEmphasized: coordinator.session.kind == .lookingLonger,
                                    helpAction: { pairingHelp = true }
                                )
                                .padding(FoldRemoteMetrics.panePadding)
                            }
                        }
                        pane(lower) {
                            if besideShown {
                                RemoteColumn(coordinator: coordinator, size: lower.size, fills: true, helpAction: { pairingHelp = true })
                            } else {
                                TabletopControls(coordinator: coordinator, size: lower.size)
                            }
                        }
                    }

                    #if DEBUG
                    // Where the fold is, for the Duo tour: nothing else may touch this band.
                    if let fold = arrangement.fold {
                        Color.clear
                            .frame(width: fold.width, height: fold.height)
                            .accessibilityElement()
                            .accessibilityIdentifier("ouro.fold")
                            .accessibilityLabel("Fold")
                            .position(x: fold.midX, y: fold.midY)
                            .allowsHitTesting(false)
                    }
                    #endif
                }
                .onChange(of: arrangement.hasPanes, initial: true) { _, panes in foldPanes = panes }
            }
        }
        .overlay(alignment: .topLeading) {
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityIdentifier("remote.root")
                .accessibilityValue(coordinator.session.fixtureName)
        }
        // On iPad, Help and Diagnostics open in an inspector column beside the remote, and on the open iPhone Duo on
        // one pane, so the trackpad stays live and the whole screen stays in use; every other iPhone, the Duo's cover
        // screen, and the inspector itself in a compact window, use a sheet.
        .sheet(isPresented: sheetShown($pairingHelp)) {
            PairingHelpView(
                target: $coordinator.selectedTarget,
                coordinator: coordinator
            )
            .driftSheet()
        }
        .sheet(isPresented: $compatibility) {
            NavigationStack {
                CompatibilityView(coordinator: coordinator)
            }
            .driftSheet()
        }
        .sheet(isPresented: $testReport) {
            NavigationStack {
                TestReportView(coordinator: coordinator)
            }
            .driftSheet()
        }
        .sheet(isPresented: sheetShown($diagnostics)) {
            NavigationStack {
                DiagnosticsView(coordinator: coordinator)
            }
                .driftSheet()
        }
        .modifier(InspectorOnPad(isPad: usesInspector, shown: inspectorShown) {
            besideContent
                .dynamicTypeSize(DynamicTypeSize.xxxLarge ... .accessibility5)
                .inspectorColumnWidth(min: 380, ideal: 460, max: 560)
        })
        .onAppear {
            coordinator.viewAppeared()
            pairingHelp = coordinator.opensPairingHelpInitially
            compatibility = coordinator.opensCompatibilityInitially
            testReport = coordinator.opensTestReportInitially
            diagnostics = coordinator.opensDiagnosticsInitially
        }
        .onDisappear { coordinator.viewDisappeared() }
    }

    /// One pane of the open iPhone Duo, at its place beside the fold.
    private func pane<Content: View>(_ frame: CGRect, @ViewBuilder content: () -> Content) -> some View {
        content()
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
    }

    /// Help or Diagnostics, whichever is open, with a Done that closes it in place.
    @ViewBuilder
    private var besideContent: some View {
        if diagnostics {
            NavigationStack {
                DiagnosticsView(coordinator: coordinator, close: { diagnostics = false })
            }
        } else {
            PairingHelpView(
                target: $coordinator.selectedTarget,
                coordinator: coordinator,
                close: { pairingHelp = false }
            )
        }
    }

    /// The same, as a panel on one pane of the open iPhone Duo: inset like a sheet, and never across the fold.
    private var besidePanel: some View {
        besideContent
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).stroke(DriftStyle.stroke, lineWidth: 1))
            .padding(8)
    }
}

/// The one remote: status above the trackpad, and the buttons under it or, on a sideways iPad, beside it. Every iPhone
/// and iPad, the iPhone Duo's cover screen, and the pane beside Help on the open Duo.
struct RemoteColumn: View {
    @ObservedObject var coordinator: RemoteCoordinator
    let size: CGSize
    let fills: Bool
    let helpAction: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let compact = size.height < 620
        let layout = RemoteLayout(size: size, idiom: UIDevice.current.userInterfaceIdiom, fills: fills)
        // One layout value for both arrangements keeps the trackpad's identity, and its touch state, across a
        // rotation.
        let arrangement = layout.controlsBeside
            ? AnyLayout(HStackLayout(spacing: 24))
            : AnyLayout(VStackLayout(spacing: compact ? 12 : 24))
        VStack(spacing: 0) {
            StatusHeader(
                session: coordinator.session,
                compact: compact,
                large: layout.largeHeader,
                helpEmphasized: coordinator.session.kind == .lookingLonger,
                helpAction: helpAction
            )
            .frame(
                height: StatusHeaderLayout.usesIntrinsicHeight(for: dynamicTypeSize) ? nil : (layout.largeHeader ? 88 : 54)
            )
            .fixedSize(
                horizontal: false,
                vertical: StatusHeaderLayout.usesIntrinsicHeight(for: dynamicTypeSize)
            )

            if !compact { Spacer().frame(height: 16) } else { Spacer().frame(height: 8) }

            arrangement {
                TrackpadView(coordinator: coordinator)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .frame(minHeight: compact ? 128 : (UIDevice.current.userInterfaceIdiom == .pad ? 470 : 320))

                ControlRow(coordinator: coordinator, layout: layout)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, compact ? 8 : 16)
        .frame(maxWidth: layout.maxWidth)
        .shadow(color: .black.opacity(0.28), radius: 24, y: 12)
    }
}

private struct StatusHeader: View {
    let session: RemoteSession
    let compact: Bool
    let large: Bool
    let helpEmphasized: Bool
    let helpAction: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var statusColor: Color { session.statusColor }

    @ViewBuilder
    var body: some View {
        if StatusHeaderLayout.usesIntrinsicHeight(for: dynamicTypeSize) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    statusDot
                    Spacer()
                    helpButton
                }
                statusCopy
            }
        } else {
            HStack(spacing: large ? 18 : 12) {
                statusDot
                statusCopy
                Spacer(minLength: 8)
                helpButton
            }
        }
    }

    private var statusDot: some View {
        Circle()
            .fill(statusColor)
            .frame(width: large ? 14 : 9, height: large ? 14 : 9)
            .overlay(Circle().stroke(statusColor.opacity(0.2), lineWidth: large ? 10 : 7))
            .padding(.leading, 4)
    }

    private var statusCopy: some View {
        VStack(alignment: .leading, spacing: large ? 4 : 2) {
            Text(session.title)
                .font(.driftRounded(large ? .title : .headline, weight: .semibold))
                .foregroundStyle(DriftStyle.textPrimary)
                .lineLimit(StatusHeaderLayout.titleLineLimit(for: dynamicTypeSize))
                .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 1 : 0.8)
                .fixedSize(
                    horizontal: false,
                    vertical: StatusHeaderLayout.usesIntrinsicHeight(for: dynamicTypeSize)
                )
                .accessibilityIdentifier("remote.status.title")
            if !compact || session.isConnected || dynamicTypeSize.isAccessibilitySize {
                Text(
                    StatusHeaderLayout.usesCompactInstructions(
                        compact: compact,
                        dynamicTypeSize: dynamicTypeSize
                    )
                        ? "Tap • Hold to drag • Two fingers to scroll"
                        : session.detail
                )
                    .font(.driftRounded(large ? .title3 : .caption))
                    .foregroundStyle(DriftStyle.textSecondary)
                    .lineLimit(StatusHeaderLayout.detailLineLimit(for: dynamicTypeSize))
                    .minimumScaleFactor(dynamicTypeSize.isAccessibilitySize ? 1 : 0.72)
                    .fixedSize(
                        horizontal: false,
                        vertical: StatusHeaderLayout.usesIntrinsicHeight(for: dynamicTypeSize)
                    )
                    .accessibilityIdentifier("remote.status.detail")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var helpButton: some View {
        RemoteHelpButton(large: large, emphasized: helpEmphasized, action: helpAction)
    }
}

extension RemoteSession {
    /// The status dot's colour: green connected, red when Drift cannot work, amber while waiting for the first pairing.
    var statusColor: Color {
        switch kind {
        case .connected: DriftStyle.connected
        case .bluetoothOff, .permissionDenied, .unsupportedHardware, .hidServiceRejected: DriftStyle.error
        case .readyToPair, .lookingLonger: DriftStyle.warning
        default: DriftStyle.textSecondary
        }
    }
}

struct RemoteHelpButton: View {
    let large: Bool
    let emphasized: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "questionmark")
                .font(.system(size: large ? 28 : 15, weight: .semibold, design: .rounded))
                .foregroundStyle(emphasized ? DriftStyle.background : DriftStyle.textPrimary)
                .frame(width: large ? 72 : 44, height: large ? 72 : 44)
                .background(emphasized ? DriftStyle.warning : DriftStyle.surface)
                .clipShape(Circle())
                .overlay(Circle().stroke(DriftStyle.stroke, lineWidth: 1))
        }
        .accessibilityIdentifier("remote.help")
        .accessibilityLabel("Connection help")
    }
}

/// How wide the remote may grow. iPhone keeps a hand-sized 420-point remote; iPad gives the trackpad the screen,
/// leaving a 64-point margin each side, up to 880 points (13-inch portrait is 1032 wide).
enum RemoteFootprint {
    static func maxWidth(in width: CGFloat, idiom: UIUserInterfaceIdiom) -> CGFloat {
        guard idiom == .pad else { return 420 }
        return max(420, min(width - 128, 880))
    }
}

/// How the remote uses the screen. iPhone, and any iPad window too short or too narrow for more, keeps the trackpad
/// above a row of 64-point buttons (56 when short). A full iPad gets 88-point buttons; in landscape they stand in a
/// column beside the trackpad, so the trackpad keeps the whole height, and the remote may grow to 1240 points.
struct RemoteLayout: Equatable {
    let maxWidth: CGFloat
    let controlsBeside: Bool
    let buttonDiameter: CGFloat
    let iconSize: CGFloat
    /// Status line and help button sized to match the 88-point buttons, so they don't read as specks on a big screen.
    let largeHeader: Bool

    /// The buttons on the open iPhone Duo's leading page. With the page to themselves they are larger, and named.
    static let bookPage = RemoteLayout(maxWidth: .infinity, controlsBeside: false, buttonDiameter: 76, iconSize: 26, largeHeader: false)

    private init(maxWidth: CGFloat, controlsBeside: Bool, buttonDiameter: CGFloat, iconSize: CGFloat, largeHeader: Bool) {
        self.maxWidth = maxWidth
        self.controlsBeside = controlsBeside
        self.buttonDiameter = buttonDiameter
        self.iconSize = iconSize
        self.largeHeader = largeHeader
    }

    /// `fills` gives the remote the whole width: the iPhone Duo's cover screen, and a page or half of its inner screen.
    init(size: CGSize, idiom: UIUserInterfaceIdiom, fills: Bool = false) {
        let compact = size.height < 620
        guard idiom == .pad, !compact else {
            maxWidth = fills ? size.width : RemoteFootprint.maxWidth(in: size.width, idiom: idiom)
            controlsBeside = false
            buttonDiameter = compact ? 56 : 64
            iconSize = compact ? 20 : 22
            largeHeader = false
            return
        }
        let landscape = size.width > size.height && size.width >= 900
        maxWidth = landscape ? max(420, min(size.width - 128, 1240)) : RemoteFootprint.maxWidth(in: size.width, idiom: idiom)
        controlsBeside = landscape
        buttonDiameter = 88
        iconSize = 30
        largeHeader = true
    }
}

enum StatusHeaderLayout {
    static func usesIntrinsicHeight(for dynamicTypeSize: DynamicTypeSize) -> Bool {
        dynamicTypeSize.isAccessibilitySize
    }

    static func titleLineLimit(for dynamicTypeSize: DynamicTypeSize) -> Int? {
        usesIntrinsicHeight(for: dynamicTypeSize) ? nil : 1
    }

    static func detailLineLimit(for dynamicTypeSize: DynamicTypeSize) -> Int? {
        usesIntrinsicHeight(for: dynamicTypeSize) ? nil : 2
    }

    static func usesCompactInstructions(
        compact: Bool,
        dynamicTypeSize: DynamicTypeSize
    ) -> Bool {
        compact && !usesIntrinsicHeight(for: dynamicTypeSize)
    }
}

private enum TrackpadSpatialSourceID: Hashable {
    case system(SpatialEventCollection.Event.ID)
    case fixture(UInt64)
}

extension TrackpadSpatialInputKind {
    init(spatialKind: SpatialEventCollection.Event.Kind) {
        if spatialKind == .touch {
            self = .touch
        } else if spatialKind == .pencil {
            self = .pencil
        } else {
            self = .pointer
        }
    }
}

extension TrackpadSpatialInputPhase {
    init(spatialPhase: SpatialEventCollection.Event.Phase) {
        if spatialPhase == .active {
            self = .active
        } else if spatialPhase == .ended {
            self = .ended
        } else {
            self = .cancelled
        }
    }
}

struct TrackpadView: View {
    @ObservedObject var coordinator: RemoteCoordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var adapter = TrackpadSpatialEventAdapter<TrackpadSpatialSourceID>()
    @State private var holdTask: Task<Void, Never>?
    @State private var generation: UInt = 0
    @State private var trace: [String] = []
    @State private var glowPoint: CGPoint?
    @State private var injectedFixture = false

    var body: some View {
        GeometryReader { _ in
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
                    .accessibilityLabel("Input trace")
                    .accessibilityValue(trace.joined(separator: "|"))
                #endif
            }
            .contentShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
            .gesture(
                SpatialEventGesture(coordinateSpace: .local)
                    .onChanged(handleSpatialEvents)
                    .onEnded { events in
                        handleSpatialEvents(events)
                        finishSpatialGesture()
                    }
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("remote.trackpad")
            .accessibilityLabel("Trackpad")
            .accessibilityHint("Glide to move the pointer. Tap to click. Hold to drag. Use two fingers to scroll.")
            .accessibilityAddTraits(.allowsDirectInteraction)
        }
        .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { cancelInteraction(traceEvent: "cancel") }
        }
        .onChange(of: coordinator.interactionEpoch) { _, _ in
            cancelInteraction(traceEvent: "epoch")
        }
        .onChange(of: coordinator.session.isConnected) { _, connected in
            if !connected { cancelInteraction(traceEvent: "disconnect") }
        }
        .onAppear { injectTwoTouchFixtureIfRequested() }
        .onDisappear {
            cancelInteraction(traceEvent: "disappear")
            adapter.resetAtGestureBoundary()
        }
    }

    private func handleSpatialEvents(_ events: SpatialEventCollection) {
        handleSpatialInputs(events.map { event in
            TrackpadSpatialInput(
                id: TrackpadSpatialSourceID.system(event.id),
                timestamp: event.timestamp,
                kind: TrackpadSpatialInputKind(spatialKind: event.kind),
                location: event.location,
                phase: TrackpadSpatialInputPhase(spatialPhase: event.phase)
            )
        })
    }

    private func handleSpatialInputs(_ inputs: [TrackpadSpatialInput<TrackpadSpatialSourceID>]) {
        let touchInputs = inputs.filter { $0.kind == .touch }
        guard coordinator.session.isConnected else {
            if touchInputs.contains(where: { $0.phase != .active }) {
                coordinator.unavailableTrackpadTap()
            }
            process(adapter.cancelActiveSequence())
            _ = adapter.process(inputs)
            process(adapter.cancelActiveSequence())
            return
        }

        let previousTouchCount = adapter.activeTouchCount
        let frameTimestamp = touchInputs.map(\.timestamp).max()
        if let latestActive = touchInputs.last(where: { $0.phase == .active }) {
            glowPoint = latestActive.location
        }

        let intents = adapter.process(inputs)
        let currentTouchCount = adapter.activeTouchCount
        if previousTouchCount == 0, currentTouchCount > 0 {
            generation &+= 1
            appendTrace("begin")
            if currentTouchCount == 1, let frameTimestamp {
                scheduleHold(for: generation, beganAt: frameTimestamp)
            }
        }
        if currentTouchCount != 1 || intents.contains(where: \.isPointerMotion) {
            holdTask?.cancel()
            holdTask = nil
        }
        process(intents)
        if currentTouchCount == 0 {
            finishTouchSequence()
        }
    }

    private func scheduleHold(for scheduledGeneration: UInt, beganAt timestamp: TimeInterval) {
        holdTask?.cancel()
        holdTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            guard adapter.activeTouchCount == 1,
                  generation == scheduledGeneration,
                  coordinator.session.isConnected else { return }
            process(adapter.hold(at: timestamp + 0.4))
        }
    }

    private func process(_ intents: [TrackpadRouterIntent]) {
        for intent in intents {
            switch intent {
            case let .motion(delta):
                appendTrace("motion")
                coordinator.sendMotion(delta)
            case .beginDrag:
                appendTrace("beginDrag")
                let accepted = coordinator.beginDrag()
                adapter.resolveDragStart(accepted: accepted)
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
            case let .scroll(detents):
                appendTrace("scroll")
                coordinator.sendScroll(detents)
            }
        }
    }

    private func cancelInteraction(traceEvent: String) {
        generation &+= 1
        holdTask?.cancel()
        holdTask = nil
        let wasActive = adapter.activeTouchCount > 0
        process(adapter.cancelActiveSequence())
        coordinator.cancelTrackpadInteraction()
        if wasActive { appendTrace(traceEvent) }
        withAnimation(.easeOut(duration: 0.18)) { glowPoint = nil }
    }

    private func finishSpatialGesture() {
        if adapter.activeTouchCount > 0 {
            cancelInteraction(traceEvent: "cancel")
        } else {
            finishTouchSequence()
        }
        adapter.resetAtGestureBoundary()
    }

    private func finishTouchSequence() {
        generation &+= 1
        holdTask?.cancel()
        holdTask = nil
        withAnimation(.easeOut(duration: 0.18)) { glowPoint = nil }
    }

    private func appendTrace(_ event: String) {
        guard trace.last != event else { return }
        trace.append(event)
    }

    private func scheduleFixtureCancellationIfRequested(for scheduledGeneration: UInt) {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        let cancelsDirectly = arguments.contains("-drift-auto-cancel-active-drag")
        let advancesEpoch = arguments.contains("-drift-auto-advance-interaction-epoch")
        let disconnects = arguments.contains("-drift-auto-disconnect-interaction")
        guard cancelsDirectly || advancesEpoch || disconnects else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(100))
            guard adapter.activeTouchCount > 0, generation == scheduledGeneration else { return }
            if advancesEpoch {
                coordinator.advanceInteractionEpochForTesting()
            } else if disconnects {
                coordinator.disconnectInteractionForTesting()
            } else {
                cancelInteraction(traceEvent: "cancel")
            }
        }
        #endif
    }

    private func injectTwoTouchFixtureIfRequested() {
        #if DEBUG
        guard !injectedFixture else { return }
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-drift-inject-incomplete-touch") {
            injectedFixture = true
            handleSpatialInputs([
                .init(id: .fixture(1), timestamp: 0, kind: .touch, location: .zero, phase: .active)
            ])
            finishSpatialGesture()
            return
        }
        guard arguments.contains("-drift-inject-two-touch-scroll") else { return }
        injectedFixture = true
        handleSpatialInputs([
            .init(id: .fixture(1), timestamp: 0, kind: .touch, location: CGPoint(x: -1, y: 0), phase: .active),
            .init(id: .fixture(2), timestamp: 0, kind: .touch, location: CGPoint(x: 1, y: 0), phase: .active)
        ])
        handleSpatialInputs([
            .init(id: .fixture(1), timestamp: 0.016, kind: .touch, location: CGPoint(x: -1, y: 12), phase: .active),
            .init(id: .fixture(2), timestamp: 0.016, kind: .touch, location: CGPoint(x: 1, y: 12), phase: .active)
        ])
        handleSpatialInputs([
            .init(id: .fixture(1), timestamp: 0.032, kind: .touch, location: CGPoint(x: -1, y: 12), phase: .ended),
            .init(id: .fixture(2), timestamp: 0.032, kind: .touch, location: CGPoint(x: 1, y: 12), phase: .ended)
        ])
        #endif
    }
}

private extension TrackpadRouterIntent {
    var isPointerMotion: Bool {
        if case .motion = self { return true }
        return false
    }
}

struct ControlRow: View {
    @ObservedObject var coordinator: RemoteCoordinator
    let layout: RemoteLayout

    var body: some View {
        let stack = layout.controlsBeside ? AnyLayout(VStackLayout(spacing: 36)) : AnyLayout(HStackLayout(spacing: 28))
        stack {
            RemoteControlButton(symbol: "arrow.uturn.backward", action: .back, layout: layout, coordinator: coordinator)
            RemoteControlButton(symbol: "circle.grid.2x2.fill", action: .home, layout: layout, coordinator: coordinator)
            RemoteControlButton(symbol: "playpause.fill", action: .playPause, layout: layout, coordinator: coordinator)
        }
        .frame(maxWidth: layout.controlsBeside ? nil : .infinity, maxHeight: layout.controlsBeside ? .infinity : nil)
        .frame(height: layout.controlsBeside ? nil : layout.buttonDiameter)
    }
}

struct RemoteControlButton: View {
    let symbol: String
    let action: RemoteAction
    let layout: RemoteLayout
    @ObservedObject var coordinator: RemoteCoordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressed = false

    private var availability: ActionAvailability { coordinator.session.availability(for: action.capability) }

    var body: some View {
        Button {
            coordinator.perform(action)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: layout.iconSize, weight: .semibold))
                .foregroundStyle(availability == .available ? DriftStyle.textPrimary : DriftStyle.textSecondary.opacity(0.42))
                .frame(width: layout.buttonDiameter, height: layout.buttonDiameter)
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

private extension View {
    /// Sheets take the page. On iPad they also start from a larger text size, so a 13-inch screen held at arm's length
    /// reads like a phone held close; larger user settings still win.
    func driftSheet() -> some View {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        return self
            .dynamicTypeSize(isPad ? DynamicTypeSize.xxxLarge ... .accessibility5 : DynamicTypeSize.xSmall ... .accessibility5)
            .presentationSizing(.page)
            .presentationCornerRadius(30)
    }
}

/// The inspector column, on iPad only. An iPhone must not have one at all: a large iPhone turned on its side opened it
/// by itself, even with its binding always false.
private struct InspectorOnPad<Column: View>: ViewModifier {
    let isPad: Bool
    @Binding var shown: Bool
    @ViewBuilder let column: () -> Column

    init(isPad: Bool, shown: Binding<Bool>, @ViewBuilder column: @escaping () -> Column) {
        self.isPad = isPad
        _shown = shown
        self.column = column
    }

    func body(content: Content) -> some View {
        // What the device is never changes while the app runs, so this never swaps the remote's view for another.
        if isPad {
            content.inspector(isPresented: $shown, content: column)
        } else {
            content
        }
    }
}
