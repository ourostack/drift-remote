import Foundation
import UIKit

struct NumericOSVersion: Equatable, Codable, Sendable {
    let major: UInt16
    let minor: UInt16
    let patch: UInt16

    static var current: NumericOSVersion {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return NumericOSVersion(
            major: UInt16(clamping: os.majorVersion),
            minor: UInt16(clamping: os.minorVersion),
            patch: UInt16(clamping: os.patchVersion)
        )
    }
}

enum ControllerDeviceClass: String, CaseIterable, Codable, Sendable {
    case iphone
    case ipad

    @MainActor static var current: ControllerDeviceClass {
        UIDevice.current.userInterfaceIdiom == .pad ? .ipad : .iphone
    }
}

/// What "Send details to support" sends: how the connection went, and nothing that names a person or a device. It
/// says whether Type was used, never what was typed.
struct SupportDetails: Equatable, Codable, Sendable {
    let schemaVersion: UInt8
    let appVersion: String
    let buildNumber: String
    let controllerClass: ControllerDeviceClass
    let controllerOS: NumericOSVersion
    let snapshot: HIDConnectionSnapshotV1
    let typeUsed: Bool
    let link: HostLinkRecord
    let history: [HIDDiagnosticEntry]

    init(
        appVersion: String,
        buildNumber: String,
        controllerClass: ControllerDeviceClass,
        controllerOS: NumericOSVersion,
        snapshot: HIDConnectionSnapshotV1,
        typeUsed: Bool,
        link: HostLinkRecord = HostLinkRecord(),
        history: [HIDDiagnosticEntry]
    ) {
        schemaVersion = 3
        self.appVersion = String(appVersion.prefix(32))
        self.buildNumber = String(buildNumber.prefix(32))
        self.controllerClass = controllerClass
        self.controllerOS = controllerOS
        self.snapshot = snapshot
        self.typeUsed = typeUsed
        self.link = link
        self.history = Array(history.sorted { $0.sequence < $1.sequence }.suffix(32))
    }

    func canonicalJSONData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}
