import Foundation

enum HIDProtocolMode: Equatable {
    case report
    case boot
}

enum RemoteCapability: String, CaseIterable, Hashable {
    case pointer
    case click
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

    var isConnected: Bool { kind == .connected }

    func availability(for capability: RemoteCapability) -> ActionAvailability {
        guard isConnected else { return .notConnected }
        if capability == .playPause, protocolMode == .boot { return .unavailableBoot }
        return capabilities.contains(capability) ? .available : .unavailableDevice
    }

    static func fixture(named name: String) -> RemoteSession? {
        switch name {
        case "permissionPrimer":
            .init(kind: .permissionPrimer, title: "One Bluetooth permission.", detail: "Drift uses Bluetooth only to appear as a remote to your other device.", fixtureName: name)
        case "preparing":
            .init(kind: .preparing, title: "Preparing remote", detail: "Setting up Bluetooth on this device.", fixtureName: name)
        case "readyToPair":
            .init(kind: .readyToPair, title: "Ready to pair", detail: "On the other device, open Settings › Bluetooth and choose Drift Remote.", fixtureName: name)
        case "connected", "compatibilityMixed":
            .init(kind: .connected, title: "Connected", detail: "Glide to move. Tap to click.", capabilities: Set(RemoteCapability.allCases), fixtureName: name)
        case "connectedMouseOnly":
            .init(kind: .connected, title: "Connected", detail: "Glide to move. Tap to click.", capabilities: [.pointer, .click], fixtureName: name)
        case "connectedMouseKeyboard":
            .init(kind: .connected, title: "Connected", detail: "Glide to move. Tap to click.", capabilities: [.pointer, .click, .back, .home], fixtureName: name)
        case "connectedMouseConsumer":
            .init(kind: .connected, title: "Connected", detail: "Glide to move. Tap to click.", capabilities: [.pointer, .click, .playPause], fixtureName: name)
        case "connectedBoot":
            .init(kind: .connected, title: "Connected", detail: "Glide to move. Tap to click.", capabilities: [.pointer, .click, .back, .home], protocolMode: .boot, fixtureName: name)
        case "disconnected", "pairingHelp":
            .init(kind: .looking, title: "Looking for your device", detail: "Wake the other device and keep Drift open.", fixtureName: name)
        case "lookingLonger":
            .init(kind: .lookingLonger, title: "Still looking", detail: "Open Pairing Help to reconnect or pair again.", fixtureName: name)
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
