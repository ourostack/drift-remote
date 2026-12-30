import Foundation

enum HIDProtocolMode: String, CaseIterable, Codable, Sendable {
    case report
    case boot
}

enum RemoteCapability: String, CaseIterable, Hashable, Codable, Sendable {
    case pointer
    case click
    case drag
    case scroll
    case back
    case type
    case home
    case playPause
    case volume
    case screenOff
    case showKeyboard

    /// Sent on the consumer page, which a device in Boot Mode doesn't read.
    var needsReportMode: Bool {
        switch self {
        case .home, .playPause, .volume, .screenOff, .showKeyboard: true
        case .pointer, .click, .drag, .scroll, .back, .type: false
        }
    }
}

enum ActionAvailability: Equatable {
    case available
    case notConnected
    case unavailableDevice
    case unavailableBoot
}

enum SessionKind: String, Equatable, CaseIterable {
    case permissionPrimer
    case preparing
    case readyToPair
    case connected
    case looking
    case lookingLonger
    case bluetoothOff
    case permissionDenied
    case unsupportedHardware
    case resetting
    case targetSleeping
    case controllerSuspended
    case hidServiceRejected
}

struct RemoteSession: Equatable {
    var kind: SessionKind
    var capabilities: Set<RemoteCapability> = []
    var protocolMode: HIDProtocolMode = .report
    var fixtureName: String

    init(kind: SessionKind, capabilities: Set<RemoteCapability> = [], protocolMode: HIDProtocolMode = .report, fixtureName: String? = nil) {
        self.kind = kind
        self.capabilities = capabilities
        self.protocolMode = protocolMode
        self.fixtureName = fixtureName ?? kind.rawValue
    }

    var isConnected: Bool { kind == .connected }

    /// The remote stays in its place while the connection comes and goes, so a thumb never loses it. Everything else,
    /// the first setup included, has the whole screen.
    var showsRemote: Bool {
        switch kind {
        case .connected, .looking, .lookingLonger, .targetSleeping, .controllerSuspended: true
        default: false
        }
    }

    func availability(for capability: RemoteCapability) -> ActionAvailability {
        guard isConnected else { return .notConnected }
        if capability.needsReportMode, protocolMode == .boot { return .unavailableBoot }
        return capabilities.contains(capability) ? .available : .unavailableDevice
    }

    static func connected(keyboard: Bool, consumer: Bool, mode: HIDProtocolMode, fixtureName: String = "connected") -> RemoteSession {
        var capabilities: Set<RemoteCapability> = [.pointer, .click, .drag]
        if mode == .report { capabilities.insert(.scroll) }
        if keyboard { capabilities.formUnion([.back, .type]) }
        if consumer, mode == .report { capabilities.formUnion([.home, .playPause, .volume, .screenOff, .showKeyboard]) }
        return RemoteSession(kind: .connected, capabilities: capabilities, protocolMode: mode, fixtureName: fixtureName)
    }

    init(snapshot: HIDConnectionSnapshotV1, hadConnectedBefore: Bool) {
        let kind: SessionKind = switch snapshot.managerState {
        case .poweredOff: .bluetoothOff
        case .unauthorized: .permissionDenied
        case .unsupported: .unsupportedHardware
        case .resetting: hadConnectedBefore ? .looking : .resetting
        case .unknown: hadConnectedBefore ? .looking : .preparing
        case .poweredOn:
            if snapshot.databasePhase == .rejected {
                .hidServiceRejected
            } else if snapshot.databasePhase != .ready || (!snapshot.hasActiveCentral && !snapshot.isAdvertising) {
                hadConnectedBefore ? .looking : .preparing
            } else if snapshot.targetControl == .suspended, snapshot.hasActiveCentral {
                .targetSleeping
            } else if snapshot.acceptsUserInput {
                .connected
            } else {
                hadConnectedBefore ? .looking : .readyToPair
            }
        }
        self.init(kind: kind, capabilities: Set(snapshot.capabilities), protocolMode: snapshot.protocolMode, fixtureName: "snapshot")
    }

    /// The title and the line under it, naming the device the person said they're controlling.
    func title(for target: TargetKind) -> String {
        switch kind {
        case .permissionPrimer: "Control your \(target.label) from bed"
        case .preparing, .resetting: "Getting ready"
        case .readyToPair: "Keep this open"
        case .connected: "Connected"
        case .looking: "Looking for your \(target.label)"
        case .lookingLonger: "Still looking for your \(target.label)"
        case .bluetoothOff: "Bluetooth is off"
        case .permissionDenied: "Drift can’t use Bluetooth"
        case .unsupportedHardware: "This device can’t be a remote"
        case .targetSleeping: "Your \(target.label) is asleep"
        case .controllerSuspended: "Paused"
        case .hidServiceRejected: "The remote couldn’t start"
        }
    }

    func detail(for target: TargetKind) -> String {
        switch kind {
        case .permissionPrimer: "Drift uses Bluetooth to be its remote. It asks for nothing else."
        case .preparing: "Starting Bluetooth."
        case .resetting: "Bluetooth is restarting. This takes a moment."
        case .readyToPair: "Waiting for your \(target.label)…"
        case .connected: "Slide to move the pointer. Tap to open. Two fingers to scroll."
        case .looking: "Keep Drift open. It connects when your \(target.label) is awake."
        case .lookingLonger: "Is it awake, with Bluetooth on?"
        case .bluetoothOff: "Turn it on in Settings or Control Center, then come back."
        case .permissionDenied: "Turn on Bluetooth for Drift in Settings, then come back."
        case .unsupportedHardware: "It doesn’t have the Bluetooth that Drift needs."
        case .targetSleeping: "Wake it to carry on."
        case .controllerSuspended: "Come back to Drift to carry on."
        case .hidServiceRejected: "Restart this device and open Drift again. If it keeps happening, send the details to support from Help."
        }
    }

    /// Named states for tests and pictures.
    static func fixture(named name: String) -> RemoteSession? {
        switch name {
        case "connected", "firstConnection", "typing", "night", "help":
            connected(keyboard: true, consumer: true, mode: .report, fixtureName: name)
        case "connectedMouseOnly":
            connected(keyboard: false, consumer: false, mode: .report, fixtureName: name)
        case "connectedMouseKeyboard":
            connected(keyboard: true, consumer: false, mode: .report, fixtureName: name)
        case "connectedMouseConsumer":
            connected(keyboard: false, consumer: true, mode: .report, fixtureName: name)
        case "connectedBoot":
            connected(keyboard: true, consumer: true, mode: .boot, fixtureName: name)
        case "found", "noAnswer": RemoteSession(kind: .readyToPair, fixtureName: name)
        case "foundAgain": RemoteSession(kind: .looking, fixtureName: name)
        default:
            SessionKind(rawValue: name).map { RemoteSession(kind: $0) }
        }
    }
}
