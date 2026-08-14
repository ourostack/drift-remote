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
    case home
    case playPause
}

enum ActionAvailability: Equatable {
    case available
    case notConnected
    case unavailableDevice
    case unavailableBoot
}

enum SessionKind: String, Equatable {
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
    var title: String
    var detail: String
    var capabilities: Set<RemoteCapability> = []
    var protocolMode: HIDProtocolMode = .report
    var fixtureName: String

    init(
        kind: SessionKind,
        title: String,
        detail: String,
        capabilities: Set<RemoteCapability> = [],
        protocolMode: HIDProtocolMode = .report,
        fixtureName: String
    ) {
        self.kind = kind
        self.title = title
        self.detail = detail
        self.capabilities = capabilities
        self.protocolMode = protocolMode
        self.fixtureName = fixtureName
    }

    var isConnected: Bool { kind == .connected }

    func availability(for capability: RemoteCapability) -> ActionAvailability {
        guard isConnected else { return .notConnected }
        if [.home, .playPause].contains(capability), protocolMode == .boot { return .unavailableBoot }
        return capabilities.contains(capability) ? .available : .unavailableDevice
    }

    static func connected(
        keyboard: Bool,
        consumer: Bool,
        mode: HIDProtocolMode,
        fixtureName: String = "connected"
    ) -> RemoteSession {
        var capabilities: Set<RemoteCapability> = [.pointer, .click, .drag]
        if mode == .report { capabilities.insert(.scroll) }
        if keyboard { capabilities.insert(.back) }
        if consumer, mode == .report { capabilities.formUnion([.home, .playPause]) }
        return RemoteSession(
            kind: .connected,
            title: "Connected",
            detail: "Glide to move. Tap to click. Hold to drag. Two fingers to scroll.",
            capabilities: capabilities,
            protocolMode: mode,
            fixtureName: fixtureName
        )
    }

    init(snapshot: HIDConnectionSnapshotV1, hadConnectedBefore: Bool) {
        protocolMode = snapshot.protocolMode
        capabilities = Set(snapshot.capabilities)
        fixtureName = "snapshot"

        switch snapshot.managerState {
        case .poweredOff:
            kind = .bluetoothOff
            title = "Bluetooth is off"
            detail = "Turn it on in Settings to use Drift."
        case .unauthorized:
            kind = .permissionDenied
            title = "Bluetooth access is off"
            detail = "Allow Bluetooth in Settings to use Drift."
        case .unsupported:
            kind = .unsupportedHardware
            title = "Bluetooth remote unavailable"
            detail = "This device can’t act as a Bluetooth remote."
        case .resetting:
            kind = .resetting
            title = "Bluetooth is restarting"
            detail = "Keep Drift open. This usually takes a moment."
        case .unknown:
            kind = .preparing
            title = "Preparing remote"
            detail = "Setting up Bluetooth on this device."
        case .poweredOn:
            if snapshot.databasePhase == .rejected {
                kind = .hidServiceRejected
                title = "Bluetooth remote unavailable"
                detail = "This iOS version rejected the remote service. Send feedback from TestFlight so we can diagnose it."
            } else if snapshot.databasePhase != .ready {
                kind = .preparing
                title = "Preparing remote"
                detail = "Setting up Bluetooth on this device."
            } else if !snapshot.hasActiveCentral, !snapshot.isAdvertising {
                kind = .preparing
                title = "Preparing remote"
                detail = "Starting the Bluetooth remote. Keep Drift open."
            } else if snapshot.targetControl == .suspended, snapshot.hasActiveCentral {
                kind = .targetSleeping
                title = "Target paused the remote"
                detail = "Wake the other device to continue."
            } else if snapshot.acceptsUserInput {
                kind = .connected
                title = "Connected"
                detail = "Glide to move. Tap to click. Hold to drag. Two fingers to scroll."
            } else if hadConnectedBefore {
                kind = .looking
                title = "Looking for your device"
                detail = "Wake the other device and keep Drift open."
            } else {
                kind = .readyToPair
                title = "Ready to connect"
                detail = "Keep Drift open. Your other device may connect automatically."
            }
        }
    }

    static func fixture(named name: String) -> RemoteSession? {
        switch name {
        case "permissionPrimer":
            .init(kind: .permissionPrimer, title: "One Bluetooth permission.", detail: "Drift uses Bluetooth only to appear as a remote to your other device.", fixtureName: name)
        case "preparing":
            .init(kind: .preparing, title: "Preparing remote", detail: "Setting up Bluetooth on this device.", fixtureName: name)
        case "readyToPair":
            .init(kind: .readyToPair, title: "Ready to connect", detail: "Keep Drift open. Your other device may connect automatically.", fixtureName: name)
        case "connected", "compatibilityMixed", "testReport", "diagnostics":
            connected(keyboard: true, consumer: true, mode: .report, fixtureName: name)
        case "connectedMouseOnly":
            connected(keyboard: false, consumer: false, mode: .report, fixtureName: name)
        case "connectedMouseKeyboard":
            connected(keyboard: true, consumer: false, mode: .report, fixtureName: name)
        case "connectedMouseConsumer":
            connected(keyboard: false, consumer: true, mode: .report, fixtureName: name)
        case "connectedBoot":
            connected(keyboard: true, consumer: true, mode: .boot, fixtureName: name)
        case "disconnected", "pairingHelp":
            .init(kind: .looking, title: "Looking for your device", detail: "Wake the other device and keep Drift open.", fixtureName: name)
        case "lookingLonger":
            .init(kind: .lookingLonger, title: "Still looking", detail: "Open Connection Help if you need the Bluetooth Settings fallback.", fixtureName: name)
        case "bluetoothOff":
            .init(kind: .bluetoothOff, title: "Bluetooth is off", detail: "Turn it on in Settings to use Drift.", fixtureName: name)
        case "permissionDenied":
            .init(kind: .permissionDenied, title: "Bluetooth access is off", detail: "Allow Bluetooth in Settings to use Drift.", fixtureName: name)
        case "unsupportedHardware":
            .init(kind: .unsupportedHardware, title: "Bluetooth remote unavailable", detail: "This device can’t act as a Bluetooth remote.", fixtureName: name)
        case "resetting":
            .init(kind: .resetting, title: "Bluetooth is restarting", detail: "Keep Drift open. This usually takes a moment.", fixtureName: name)
        case "targetSleeping":
            .init(kind: .targetSleeping, title: "Target paused the remote", detail: "Wake the other device to continue.", fixtureName: name)
        case "controllerSuspended":
            .init(kind: .controllerSuspended, title: "Remote paused", detail: "Return to Drift to resume controls.", fixtureName: name)
        case "hidServiceRejected":
            .init(kind: .hidServiceRejected, title: "Bluetooth remote unavailable", detail: "This iOS version rejected the remote service. Send feedback from TestFlight so we can diagnose it.", fixtureName: name)
        default:
            nil
        }
    }
}
