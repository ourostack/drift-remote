import SwiftUI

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
    @State private var ripples: [Ripple] = []

    private struct Ripple: Identifiable {
        let id = UUID()
        let point: CGPoint
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: DriftStyle.padCorner, style: .continuous) }

    /// `showSteps` opens Help, for when the other device can't be found.
    let showSteps: () -> Void
    /// True on an open Duo, whose other half already lists what each touch does.
    var gesturesElsewhere = false

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                shape.fill(DriftStyle.surface)
                if coordinator.session.isConnected, let glowPoint {
                    RadialGradient(colors: [DriftStyle.moonlight.opacity(0.34), DriftStyle.moonlight.opacity(0.10), .clear], center: .center, startRadius: 0, endRadius: 90)
                        .frame(width: 180, height: 180)
                        .position(glowPoint)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
                ForEach(ripples) { ripple in
                    TapRipple(moves: !reduceMotion) { ripples.removeAll { $0.id == ripple.id } }
                        .position(ripple.point)
                        .allowsHitTesting(false)
                }
                shape.stroke(DriftStyle.edge, lineWidth: 1)

                PadMessage(coordinator: coordinator, room: proxy.size, gesturesElsewhere: gesturesElsewhere, showSteps: showSteps)

                #if DEBUG
                Color.clear
                    .frame(width: 1, height: 1)
                    .accessibilityElement()
                    .accessibilityIdentifier("remote.trackpad.trace")
                    .accessibilityLabel("Input trace")
                    .accessibilityValue(trace.joined(separator: "|"))
                #endif
            }
            .contentShape(shape)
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
            .accessibilityHint("Slide to move the pointer. Tap to open. Hold, then slide, to drag. Two fingers to scroll.")
            .accessibilityAddTraits(.allowsDirectInteraction)
        }
        .clipShape(shape)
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
                if let glowPoint { ripples.append(Ripple(point: glowPoint)) }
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
        withAnimation(.easeOut(duration: 0.6)) { glowPoint = nil }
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
        withAnimation(.easeOut(duration: 0.6)) { glowPoint = nil }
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

/// One ring where a tap landed. With Reduce Motion it fades without growing.
private struct TapRipple: View {
    let moves: Bool
    let finished: () -> Void
    @State private var spread = false

    var body: some View {
        Circle()
            .stroke(DriftStyle.moonlight.opacity(spread ? 0 : 0.7), lineWidth: 2)
            .frame(width: 44, height: 44)
            .scaleEffect(spread && moves ? 2 : 1)
            .onAppear {
                withAnimation(.easeOut(duration: 0.45)) { spread = true } completion: { finished() }
            }
    }
}

/// What the trackpad says when there is something to say: how to use it, the first time, and what to do while the
/// other device can't be reached. Otherwise it's an empty pad: anything drawn on it would look like a button.
private struct PadMessage: View {
    @ObservedObject var coordinator: RemoteCoordinator
    let room: CGSize
    let gesturesElsewhere: Bool
    let showSteps: () -> Void

    var body: some View {
        let session = coordinator.session
        Group {
            if session.isConnected {
                if !coordinator.gesturesLearned, !gesturesElsewhere {
                    VStack(spacing: 24) {
                        if room.height > 300 { Moon(lit: true, size: 72) }
                        GestureList(centred: true)
                    }
                }
            } else {
                VStack(spacing: 14) {
                    if room.height > 280, !coordinator.offersDevices { Moon(lit: false, size: 72).padding(.bottom, 6) }
                    Text(coordinator.setupTitle)
                        .font(.driftRounded(.title2, weight: .semibold))
                        .foregroundStyle(DriftStyle.words)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("pad.title")
                    Text(coordinator.setupDetail)
                        .font(.driftRounded(.body))
                        .foregroundStyle(DriftStyle.quietWords)
                    if coordinator.offersDevices { NearbyDevices(coordinator: coordinator, most: room.height > 340 ? 2 : 1).frame(maxWidth: 360) }
                    if session.kind == .looking || session.kind == .lookingLonger {
                        Button("Show the steps", action: showSteps)
                            .buttonStyle(.ouro(session.kind == .lookingLonger && !coordinator.offersDevices ? .solid : .outline, shape: .pill))
                            .padding(.top, 6)
                            .accessibilityIdentifier("pad.steps")
                    }
                }
                .multilineTextAlignment(.center)
            }
        }
        .allowsHitTesting(!session.isConnected)
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .minimumScaleFactor(0.7)
    }
}

/// What each touch does, in the fewest words.
struct GestureList: View {
    var centred = false
    var includesDrag = false

    private var rows: [(symbol: String, words: String)] {
        [("hand.draw", "Slide to move the pointer"), ("hand.tap", "Tap to open"), ("arrow.up.and.down", "Two fingers to scroll")]
            + (includesDrag ? [("hand.point.up.left", "Hold, then slide, to drag")] : [])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(rows, id: \.words) { row in
                HStack(spacing: 14) {
                    Image(systemName: row.symbol)
                        .foregroundStyle(DriftStyle.moonlight)
                        .frame(width: 32)
                        .accessibilityHidden(true)
                    Text(row.words)
                        .foregroundStyle(DriftStyle.words)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .font(.driftRounded(centred ? .title3 : .body, weight: .medium))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("remote.gestures")
    }
}
