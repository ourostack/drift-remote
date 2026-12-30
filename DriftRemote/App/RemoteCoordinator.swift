import Combine
import CoreBluetooth
import OuroHX
import SwiftUI
import UIKit
#if DEBUG
import notify
#endif

enum RemoteAction: Equatable {
    case click
    case key(RemoteKey)

    var capability: RemoteCapability {
        switch self {
        case .click: .click
        case let .key(key): key.capability
        }
    }
}

enum RemoteHapticEvent: Equatable {
    case accepted(RemoteAction)
    case connected
    case dragBegan
    case warning
}

/// One short line where the connection is named, for as long as it takes to read.
enum RemoteNotice: Equatable {
    case volumeMayBelongToTheTV
    case typingStopped

    var words: String {
        switch self {
        case .volumeMayBelongToTheTV: "No change? Use the TV’s volume."
        case .typingStopped: "Typing stopped. Check what arrived."
        }
    }
}

@MainActor
final class RemoteCoordinator: ObservableObject {
    /// What the Type bar shows. It lives only while the bar is open.
    struct Typing: Equatable {
        var line = ""
        /// The last character that has no key, so the bar can say so.
        var refused: Character?
    }

    @Published private(set) var session: RemoteSession
    @Published private(set) var interactionEpoch: UInt64 = 0
    @Published private(set) var typing: Typing?
    @Published private(set) var notice: RemoteNotice?
    @Published private(set) var isDark = false
    @Published private(set) var gesturesLearned: Bool
    /// Devices to tap, and what came of the last tap.
    @Published private(set) var nearby: [NearbyDevice] = []
    @Published private(set) var attempt: HostAttempt = .none
    @Published var buttonsOnLeft: Bool {
        didSet { preferences.buttonsOnLeft = buttonsOnLeft }
    }
    @Published var selectedTarget: TargetKind {
        didSet {
            preferences.selectedTarget = selectedTarget
            nearby = ofTheRightKind(found)
        }
    }

    private let preferences: DriftPreferences
    private var peripheral: (any HIDPeripheralControlling)?
    private let peripheralFactory: @MainActor () -> any HIDPeripheralControlling
    private let hostLink: (any HostLinking)?
    private let haptic: (RemoteHapticEvent) -> Void
    private let idleTimerOwner: IdleTimerPolicyOwner
    private let now: () -> Date
    private let screenReaderRunning: () -> Bool
    private var lookupTask: Task<Void, Never>?
    private var noticeTask: Task<Void, Never>?
    private var volumeTask: Task<Void, Never>?
    private var nightTask: Task<Void, Never>?
    private var pointerEngine = PointerEngine()
    private var typed = TypingQueue()
    private var typeUsed = false
    private var volumeNoticeEpoch: UInt64?
    private var night: NightWatch
    private var dragActive = false
    private var applicationActive = false
    private var inForeground = false
    private var found: [NearbyDevice] = []
    private var viewVisible = false
    private var inputAccepted = false
    private var latestSnapshot: HIDConnectionSnapshotV1
    private let fixtureMode: Bool

    init(
        preferences: DriftPreferences = DriftPreferences(),
        fixtureName: String? = RemoteCoordinator.launchFixture,
        peripheralFactory: @escaping @MainActor () -> any HIDPeripheralControlling = { HIDPeripheralController() },
        hostLink: (any HostLinking)? = nil,
        haptic: ((RemoteHapticEvent) -> Void)? = nil,
        idleTimerOwner: IdleTimerPolicyOwner = IdleTimerPolicyOwner(),
        now: @escaping () -> Date = { Date() },
        screenReaderRunning: @escaping () -> Bool = { UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning }
    ) {
        self.preferences = preferences
        self.peripheralFactory = peripheralFactory
        self.hostLink = hostLink
        self.haptic = haptic ?? Haptics.play
        self.idleTimerOwner = idleTimerOwner
        self.now = now
        self.screenReaderRunning = screenReaderRunning
        self.night = NightWatch(lastTouch: now())
        self.selectedTarget = Self.launchTarget ?? preferences.selectedTarget
        self.buttonsOnLeft = preferences.buttonsOnLeft
        preferences.removeRetired()

        if let fixtureName, let fixture = RemoteSession.fixture(named: fixtureName) {
            session = fixture
            fixtureMode = true
            inputAccepted = fixture.isConnected
            latestSnapshot = Self.fixtureSnapshot(for: fixture)
            gesturesLearned = fixtureName != "firstConnection"
            if fixtureName == "typing" { typing = Typing(line: "the grand budapest hotel") }
            if fixtureName == "night" { isDark = true }
            if ["found", "foundAgain", "noAnswer"].contains(fixtureName) {
                let device = NearbyDevice(id: UUID(), name: "Sam’s \(selectedTarget.label)")
                found = [device]
                nearby = found
                if fixtureName == "noAnswer" { attempt = .noAnswer(device.id) }
            }
        } else {
            fixtureMode = false
            gesturesLearned = preferences.gesturesLearned
            latestSnapshot = Self.fixtureSnapshot(for: RemoteSession(kind: .preparing))
            session = RemoteSession(kind: !preferences.onboardingCompleted ? .permissionPrimer
                : preferences.hadConnectedBefore ? .looking : .preparing)
            hostLink?.remembered = preferences.lastDevice
            hostLink?.onChange = { [weak self] in self?.hostLinkChanged() }
        }
        #if DEBUG
        if fixtureMode, let next = Self.launchArgument("-drift-fixture-then") {
            var token: Int32 = 0
            notify_register_dispatch("bot.ouro.drift.fixture-then", &token, .main) { [weak self] _ in self?.showFixture(next) }
        }
        #endif
    }

    var opensHelpInitially: Bool { session.fixtureName == "help" }

    func viewAppeared() {
        viewVisible = true
        updateNight()
    }

    func viewDisappeared() {
        viewVisible = false
        updateNight()
    }

    func stop() {
        inputAccepted = false
        viewVisible = false
        stopEverythingHeld()
        updateNight()
        lookupTask?.cancel()
        lookupTask = nil
        hostLink?.stop()
        peripheral?.delegate = nil
        peripheral?.stop()
        peripheral = nil
    }

    func continuePermission() {
        guard !fixtureMode else {
            session = RemoteSession(kind: .readyToPair)
            return
        }
        preferences.onboardingCompleted = true
        session = RemoteSession(kind: .preparing)
        beginBluetooth()
    }

    // MARK: Trackpad

    func sendMotion(_ delta: CGVector) {
        guard session.availability(for: .pointer) == .available else { return }
        learnGestures()
        for packet in pointerEngine.packets(for: delta) {
            _ = peripheral?.sendMotion(x: packet.x, y: packet.y)
        }
    }

    func sendScroll(_ detents: Int8) {
        guard detents != 0, session.availability(for: .scroll) == .available else { return }
        if !fixtureMode { _ = peripheral?.sendScroll(detents: detents) }
    }

    func beginDrag() -> Bool {
        guard session.availability(for: .drag) == .available, !dragActive else { return false }
        #if DEBUG
        let fixtureAcceptsDrag = !ProcessInfo.processInfo.arguments.contains("-drift-reject-drag")
        #else
        let fixtureAcceptsDrag = true
        #endif
        let accepted = fixtureMode ? fixtureAcceptsDrag : (peripheral?.beginDrag() ?? false)
        if accepted {
            dragActive = true
            haptic(.dragBegan)
        } else {
            haptic(.warning)
        }
        return accepted
    }

    func sendDragMotion(_ delta: CGVector) {
        guard dragActive, session.availability(for: .pointer) == .available else { return }
        for packet in pointerEngine.packets(for: delta) {
            if !fixtureMode { _ = peripheral?.sendDragMotion(x: packet.x, y: packet.y) }
        }
    }

    func endDrag() {
        guard dragActive else { return }
        if !fixtureMode { _ = peripheral?.endDrag() }
        dragActive = false
        pointerEngine.reset()
    }

    func cancelTrackpadInteraction() {
        endDrag()
        pointerEngine.reset()
    }

    func unavailableTrackpadTap() {
        guard !session.isConnected else { return }
        haptic(.warning)
    }

    private func learnGestures() {
        guard !gesturesLearned else { return }
        gesturesLearned = true
        if !fixtureMode { preferences.gesturesLearned = true }
    }

    // MARK: Buttons

    func perform(_ action: RemoteAction) {
        guard session.availability(for: action.capability) == .available else {
            haptic(.warning)
            return
        }
        if action == .click { learnGestures() }
        let accepted = fixtureMode || send(action)
        haptic(accepted ? .accepted(action) : .warning)
    }

    private func send(_ action: RemoteAction) -> Bool {
        switch action {
        case .click: peripheral?.sendClick() ?? false
        case let .key(key): peripheral?.send(key.press) ?? false
        }
    }

    /// A finger on a volume button: one press now, then one after another while it stays down. Each waits for the last
    /// to finish, so lifting the finger stops at once and nothing is left to arrive late.
    func beginVolume(_ key: RemoteKey) {
        endVolume()
        perform(.key(key))
        guard session.availability(for: .volume) == .available else { return }
        if volumeNoticeEpoch != interactionEpoch {
            volumeNoticeEpoch = interactionEpoch
            show(.volumeMayBelongToTheTV)
        }
        guard !fixtureMode else { return }
        volumeTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(450))
                while let self, self.session.isConnected {
                    self.repeatVolume(key)
                    try await Task.sleep(for: .milliseconds(150))
                }
            } catch {}
        }
    }

    func repeatVolume(_ key: RemoteKey) {
        guard session.isConnected, peripheral?.isIdle == true else { return }
        _ = peripheral?.send(key.press)
        touched()
    }

    func endVolume() {
        volumeTask?.cancel()
        volumeTask = nil
    }

    // MARK: Typing

    func beginTyping() {
        guard session.availability(for: .type) == .available else {
            haptic(.warning)
            return
        }
        typing = Typing()
        typeUsed = true
        haptic(.accepted(.click))
    }

    /// Closes the bar. Whatever was typed still goes.
    func endTyping() { typing = nil }

    func type(_ text: String) {
        guard typing != nil else { return }
        touched()
        for character in text {
            if character.isNewline {
                add(KeyStroke.returnKey)
                endTyping()
                return
            }
            guard let press = KeyStroke.press(for: character) else {
                typing?.refused = character
                haptic(.warning)
                continue
            }
            typing?.refused = nil
            typing?.line.append(character)
            add(press)
        }
    }

    /// Goes to the other device even when the line here is empty: its search box may already have words in it.
    func deleteBackward() {
        guard typing != nil else { return }
        touched()
        typing?.refused = nil
        _ = typing?.line.popLast()
        add(KeyStroke.deleteBackward)
    }

    private func add(_ press: HIDPress) {
        guard !fixtureMode else { return }
        typed.add(press)
        sendNextTypedKey()
    }

    private func sendNextTypedKey() {
        guard let peripheral, peripheral.isIdle, let press = typed.takeNext() else { return }
        if !peripheral.send(press) { typed.putBack(press) }
    }

    /// The connection these keys were meant for is gone. They are thrown away, never kept for the next one.
    private func stopTyping() {
        guard typing != nil || !typed.isEmpty else { return }
        typed.clear()
        typing = nil
        show(.typingStopped)
    }

    // MARK: Notices

    private func show(_ next: RemoteNotice) {
        notice = next
        AccessibilityNotification.Announcement(next.words).post()
        noticeTask?.cancel()
        noticeTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            self?.notice = nil
        }
    }

    // MARK: Night

    /// Any touch anywhere in the app.
    func touched() {
        night.lastTouch = now()
        updateNight()
    }

    /// Works out whether the phone should be dark and whether it stays awake, and comes back when that could change.
    func updateNight() {
        let time = now()
        let connected = inputAccepted && session.isConnected
        idleTimerOwner.setDemand(viewVisible && applicationActive && night.staysReady(at: time, connected: connected))
        nightTask?.cancel()
        guard viewVisible, applicationActive, !fixtureMode else { return }
        let dark = night.isDark(at: time, canDim: session.showsRemote && typing == nil && !helpShown && !screenReaderRunning())
        if dark != isDark { isDark = dark }
        guard let wait = night.nextChange(after: time, connected: connected) else { return }
        nightTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(wait + 0.05)) } catch { return }
            self?.updateNight()
        }
    }

    /// Reading Help isn't being asleep.
    var helpShown = false {
        didSet { if helpShown != oldValue { touched() } }
    }

    #if DEBUG
    /// Fixtures don't keep time, so the pictures of the dark phone wake by hand.
    func wakeFixture() { if fixtureMode { isDark = false } }
    #endif

    // MARK: Support

    func supportDetails() -> SupportDetails {
        let info = Bundle.main.infoDictionary ?? [:]
        return SupportDetails(
            appVersion: info["CFBundleShortVersionString"] as? String ?? "unknown",
            buildNumber: info["CFBundleVersion"] as? String ?? "unknown",
            controllerClass: .current,
            controllerOS: .current,
            snapshot: latestSnapshot,
            typeUsed: typeUsed,
            link: hostLink?.record ?? HostLinkRecord(),
            history: peripheral?.diagnosticJournal ?? []
        )
    }

    #if DEBUG
    func advanceInteractionEpochForTesting() {
        guard fixtureMode else { return }
        interactionEpoch &+= 1
    }

    /// What Bluetooth answers later, for a test that first reads what Drift says without it.
    private func showFixture(_ name: String) {
        guard fixtureMode, let fixture = RemoteSession.fixture(named: name) else { return }
        latestSnapshot = Self.fixtureSnapshot(for: fixture)
        inputAccepted = fixture.isConnected
        found = name == "found" ? [NearbyDevice(id: UUID(), name: "Sam’s \(selectedTarget.label)")] : []
        nearby = found
        session = fixture
    }

    func disconnectInteractionForTesting() {
        guard fixtureMode else { return }
        cancelTrackpadInteraction()
        session = RemoteSession(kind: .looking)
    }
    #endif

    // MARK: Connection

    func scenePhaseChanged(_ phase: ScenePhase) {
        applicationActive = phase == .active
        inForeground = phase == .active || (phase == .inactive && inForeground)
        if phase == .active {
            touched()
        } else {
            inputAccepted = false
            if !fixtureMode { stopEverythingHeld() }
            updateNight()
        }
        guard !fixtureMode else { return }
        switch phase {
        case .inactive:
            peripheral?.setApplicationActive(false)
        case .background:
            lookupTask?.cancel()
            peripheral?.setApplicationActive(false)
            if preferences.hadConnectedBefore { session = RemoteSession(kind: .controllerSuspended) }
        case .active:
            if !preferences.onboardingCompleted {
                session = RemoteSession(kind: .permissionPrimer)
            } else if peripheral == nil {
                beginBluetooth()
            } else {
                peripheral?.setApplicationActive(true)
            }
        @unknown default:
            assertionFailure("Unhandled scene phase")
        }
        updateHostLink()
    }

    /// Someone tapped a device: open the connection from here.
    func connect(to device: NearbyDevice) {
        touched()
        haptic(.accepted(.click))
        if fixtureMode { attempt = .trying(device.id) } else { hostLink?.choose(device.id) }
    }

    /// Nearby devices are worth showing only while Drift waits for one.
    var offersDevices: Bool {
        !nearby.isEmpty && [.readyToPair, .looking, .lookingLonger].contains(session.kind)
    }

    /// What came of the last tap, while the device tapped is one of those on screen.
    var shownAttempt: HostAttempt { nearby.contains { $0.id == attempt.device } ? attempt : .none }

    var setupTitle: String {
        guard offersDevices else { return session.title(for: selectedTarget) }
        return switch shownAttempt {
        case .none: "Tap your \(selectedTarget.label)"
        case .trying: "Connecting"
        case .noAnswer: "No answer yet"
        }
    }

    var setupDetail: String {
        guard offersDevices else { return session.detail(for: selectedTarget) }
        return switch shownAttempt {
        case .none: "Wake and unlock it first."
        case .trying: "Keep both awake."
        case .noAnswer: "Tap it to try again."
        }
    }

    private func hostLinkChanged() {
        guard let hostLink else { return }
        found = hostLink.nearby
        nearby = ofTheRightKind(found)
        if hostLink.attempt != attempt {
            attempt = hostLink.attempt
            if case .noAnswer = attempt { haptic(.warning) }
            if offersDevices { AccessibilityNotification.Announcement("\(setupTitle). \(setupDetail)").post() }
        }
        if preferences.lastDevice != hostLink.remembered { preferences.lastDevice = hostLink.remembered }
    }

    /// Leaves out an iPhone when an iPad is being controlled, and the other way round. A name that says neither stays.
    private func ofTheRightKind(_ devices: [NearbyDevice]) -> [NearbyDevice] {
        let saysSo = { (device: NearbyDevice) in device.name.localizedCaseInsensitiveContains(self.selectedTarget.label) }
        let saysAnother = { (device: NearbyDevice) in TargetKind.allCases.contains { device.name.localizedCaseInsensitiveContains($0.label) } }
        return devices.filter(saysSo) + devices.filter { !saysSo($0) && !saysAnother($0) }
    }

    /// Drift reaches out only while it's on screen, its keyboard is published and nothing is using it.
    private func updateHostLink() {
        guard !fixtureMode else { return }
        let ready = latestSnapshot.managerState == .poweredOn && latestSnapshot.databasePhase == .ready
        hostLink?.update(present: inForeground, ready: ready, acceptedBy: latestSnapshot.hasActiveCentral ? peripheral?.activeCentral : nil)
    }

    private func stopEverythingHeld() {
        cancelTrackpadInteraction()
        endVolume()
        stopTyping()
    }

    /// Only once Drift is on screen. iOS can still start Drift by itself for what an older build saved, and touching
    /// Bluetooth then is what crashed build 8, over and over.
    private func beginBluetooth() {
        guard peripheral == nil else { return }
        let controller = peripheralFactory()
        controller.delegate = self
        peripheral = controller
        controller.start()
        if applicationActive { controller.setApplicationActive(true) }
    }

    /// After a while without an answer, say more. The first setup already shows every step, so it stays as it is.
    private func waitForAnAnswer() {
        lookupTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(15)) } catch { return }
            guard let self, self.session.kind == .looking else { return }
            self.session = RemoteSession(kind: .lookingLonger)
        }
    }

    private static func fixtureSnapshot(for session: RemoteSession) -> HIDConnectionSnapshotV1 {
        let connected = session.isConnected
        var roles: [HIDReportRole] = connected ? [.reportMouse] : []
        if session.capabilities.contains(.back) { roles.append(.reportKeyboard) }
        if session.capabilities.contains(.home) { roles.append(.consumer) }
        return HIDConnectionSnapshotV1(
            sequence: 0,
            connectionEpoch: connected ? 1 : 0,
            databaseGeneration: 0,
            managerState: connected ? .poweredOn : .unknown,
            databasePhase: connected ? .ready : .absent,
            databaseOrigin: connected ? .installed : .none,
            protocolMode: session.protocolMode,
            targetControl: .active,
            isAdvertising: connected,
            anonymousCentralCount: connected ? 1 : 0,
            hasActiveCentral: connected,
            activeSubscribedRoles: roles,
            baselinePendingRoles: [],
            capabilities: Array(session.capabilities),
            acceptsUserInput: connected
        )
    }

    #if DEBUG
    private static func launchArgument(_ name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    private static var launchFixture: String? { launchArgument("-drift-fixture") }
    private static var launchTarget: TargetKind? { launchArgument("-drift-target").flatMap(TargetKind.init) }
    #else
    private static let launchFixture: String? = nil
    private static let launchTarget: TargetKind? = nil
    #endif
}

@MainActor
extension RemoteCoordinator: HIDPeripheralControllerDelegate {
    func peripheralController(_ controller: any HIDPeripheralEventSource, didPublish snapshot: HIDConnectionSnapshotV1) {
        latestSnapshot = snapshot
        let newConnection = snapshot.connectionEpoch != interactionEpoch
        if newConnection || !snapshot.acceptsUserInput { stopEverythingHeld() }
        if newConnection { interactionEpoch = snapshot.connectionEpoch }
        lookupTask?.cancel()
        let next = RemoteSession(snapshot: snapshot, hadConnectedBefore: preferences.hadConnectedBefore)
        // Still looking is still looking: don't start the wait over for every small Bluetooth event.
        session = session.kind == .lookingLonger && next.kind == .looking ? RemoteSession(kind: .lookingLonger) : next
        inputAccepted = snapshot.acceptsUserInput
        if snapshot.acceptsUserInput {
            if !preferences.hadConnectedBefore {
                preferences.hadConnectedBefore = true
                haptic(.connected)
            }
        } else if session.kind == .looking {
            waitForAnAnswer()
        }
        updateHostLink()
        updateNight()
    }

    func peripheralControllerDidBecomeIdle(_ controller: any HIDPeripheralEventSource) {
        guard !typed.isEmpty else { return }
        sendNextTypedKey()
    }
}

@MainActor
private enum Haptics {
    static func play(_ event: RemoteHapticEvent) {
        switch event {
        case .connected: _ = OuroHaptics.play(.finished)
        case let .accepted(action):
            let style: UIImpactFeedbackGenerator.FeedbackStyle = switch action {
            case .click: .soft
            case .key(.playPause): .medium
            case .key: .light
            }
            UIImpactFeedbackGenerator(style: style).impactOccurred()
        case .dragBegan:
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        case .warning: _ = OuroHaptics.play(.warned)
        }
    }
}
