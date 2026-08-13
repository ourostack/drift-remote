import Foundation
import UIKit

struct NumericOSVersion: Equatable, Codable, Sendable {
    let major: UInt16
    let minor: UInt16
    let patch: UInt16

    init(major: UInt16, minor: UInt16, patch: UInt16) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let major = try values.decode(Int.self, forKey: .major)
        let minor = try values.decode(Int.self, forKey: .minor)
        let patch = try values.decode(Int.self, forKey: .patch)
        guard let boundedMajor = UInt16(exactly: major),
              let boundedMinor = UInt16(exactly: minor),
              let boundedPatch = UInt16(exactly: patch) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "OS version component is outside UInt16")
            )
        }
        self.init(major: boundedMajor, minor: boundedMinor, patch: boundedPatch)
    }
}

enum ControllerDeviceClass: String, CaseIterable, Codable, Sendable {
    case iphone
    case ipad
}

enum TargetDeviceClass: String, CaseIterable, Codable, Sendable {
    case iphone
    case ipad
    case unknown

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: raw) ?? .unknown
    }
}

enum AccountCorrelation: String, CaseIterable, Codable, Sendable {
    case same
    case different
    case unknown

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: raw) ?? .unknown
    }
}

enum AssociationKind: String, CaseIterable, Codable, Sendable {
    case fresh
    case returning
    case unknown

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: raw) ?? .unknown
    }
}

enum WorkflowResult: String, CaseIterable, Codable, Sendable {
    case worked
    case failed
    case unknown

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: raw) ?? .unknown
    }
}

enum TargetOSVersion: Equatable, Codable, Sendable {
    case unknown
    case version(NumericOSVersion)

    private enum CodingKeys: String, CodingKey {
        case kind
        case major
        case minor
        case patch
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard try values.decode(String.self, forKey: .kind) == "version",
              let major = try? values.decode(Int.self, forKey: .major),
              let minor = try? values.decode(Int.self, forKey: .minor),
              let patch = try? values.decode(Int.self, forKey: .patch),
              let boundedMajor = UInt16(exactly: major),
              let boundedMinor = UInt16(exactly: minor),
              let boundedPatch = UInt16(exactly: patch) else {
            self = .unknown
            return
        }
        self = .version(.init(major: boundedMajor, minor: boundedMinor, patch: boundedPatch))
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .unknown:
            try values.encode("unknown", forKey: .kind)
        case let .version(version):
            try values.encode("version", forKey: .kind)
            try values.encode(version.major, forKey: .major)
            try values.encode(version.minor, forKey: .minor)
            try values.encode(version.patch, forKey: .patch)
        }
    }
}

struct PhysicalTestControllerContext: Equatable, Sendable {
    let controllerClass: ControllerDeviceClass
    let controllerOS: NumericOSVersion
}

struct PhysicalTestReportV1: Equatable, Codable, Sendable {
    let schemaVersion: UInt8
    var controllerClass: ControllerDeviceClass
    var controllerOS: NumericOSVersion
    var targetClass: TargetDeviceClass
    var targetOS: TargetOSVersion
    var accountCorrelation: AccountCorrelation
    var association: AssociationKind
    var connect: WorkflowResult
    var reconnect: WorkflowResult
    var interruptionRecovery: WorkflowResult
    var videoLaunch: WorkflowResult
    var playback: WorkflowResult
    var sleepWake: WorkflowResult
    var videoApp: String
    var adapterTV: String

    init(controllerClass: ControllerDeviceClass, controllerOS: NumericOSVersion) {
        schemaVersion = 1
        self.controllerClass = controllerClass
        self.controllerOS = controllerOS
        targetClass = .unknown
        targetOS = .unknown
        accountCorrelation = .unknown
        association = .unknown
        connect = .unknown
        reconnect = .unknown
        interruptionRecovery = .unknown
        videoLaunch = .unknown
        playback = .unknown
        sleepWake = .unknown
        videoApp = ""
        adapterTV = ""
    }

    var workflowResults: [WorkflowResult] {
        [connect, reconnect, interruptionRecovery, videoLaunch, playback, sleepWake]
    }

    func canonicalJSONData() throws -> Data {
        let report = normalized()
        return CanonicalJSON.object([
            ("schemaVersion", String(report.schemaVersion)),
            ("controllerClass", CanonicalJSON.string(report.controllerClass.rawValue)),
            ("controllerOS", Self.numericOSJSON(report.controllerOS)),
            ("targetClass", CanonicalJSON.string(report.targetClass.rawValue)),
            ("targetOS", Self.targetOSJSON(report.targetOS)),
            ("accountCorrelation", CanonicalJSON.string(report.accountCorrelation.rawValue)),
            ("association", CanonicalJSON.string(report.association.rawValue)),
            ("connect", CanonicalJSON.string(report.connect.rawValue)),
            ("reconnect", CanonicalJSON.string(report.reconnect.rawValue)),
            ("interruptionRecovery", CanonicalJSON.string(report.interruptionRecovery.rawValue)),
            ("videoLaunch", CanonicalJSON.string(report.videoLaunch.rawValue)),
            ("playback", CanonicalJSON.string(report.playback.rawValue)),
            ("sleepWake", CanonicalJSON.string(report.sleepWake.rawValue)),
            ("videoApp", CanonicalJSON.string(report.videoApp)),
            ("adapterTV", CanonicalJSON.string(report.adapterTV))
        ])
    }

    private static func numericOSJSON(_ version: NumericOSVersion) -> String {
        "{\"major\":\(version.major),\"minor\":\(version.minor),\"patch\":\(version.patch)}"
    }

    private static func targetOSJSON(_ targetOS: TargetOSVersion) -> String {
        switch targetOS {
        case .unknown:
            "{\"kind\":\"unknown\"}"
        case let .version(version):
            "{\"kind\":\"version\",\"major\":\(version.major),\"minor\":\(version.minor),\"patch\":\(version.patch)}"
        }
    }

    func saving(controllerContext: PhysicalTestControllerContext) -> PhysicalTestReportV1 {
        var result = normalized()
        result.controllerClass = controllerContext.controllerClass
        result.controllerOS = controllerContext.controllerOS
        return result
    }

    func normalized() -> PhysicalTestReportV1 {
        var result = self
        result.videoApp = Self.normalize(videoApp, limit: 80)
        result.adapterTV = Self.normalize(adapterTV, limit: 160)
        return result
    }

    private static func normalize(_ value: String, limit: Int) -> String {
        let lineNormalized = value
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = lineNormalized.split(separator: "\n", omittingEmptySubsequences: false).compactMap { line -> String? in
            let collapsed = line.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            return collapsed.isEmpty ? nil : collapsed
        }
        return String(lines.joined(separator: "\n").prefix(limit))
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case controllerClass
        case controllerOS
        case targetClass
        case targetOS
        case accountCorrelation
        case association
        case connect
        case reconnect
        case interruptionRecovery
        case videoLaunch
        case playback
        case sleepWake
        case videoApp
        case adapterTV
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let version = try values.decode(UInt8.self, forKey: .schemaVersion)
        guard version == 1 else {
            throw DecodingError.dataCorruptedError(
                forKey: .schemaVersion,
                in: values,
                debugDescription: "Unsupported physical report schema"
            )
        }
        schemaVersion = version
        controllerClass = try values.decode(ControllerDeviceClass.self, forKey: .controllerClass)
        controllerOS = try values.decode(NumericOSVersion.self, forKey: .controllerOS)
        targetClass = try values.decode(TargetDeviceClass.self, forKey: .targetClass)
        targetOS = try values.decode(TargetOSVersion.self, forKey: .targetOS)
        accountCorrelation = try values.decode(AccountCorrelation.self, forKey: .accountCorrelation)
        association = try values.decode(AssociationKind.self, forKey: .association)
        connect = try values.decode(WorkflowResult.self, forKey: .connect)
        reconnect = try values.decode(WorkflowResult.self, forKey: .reconnect)
        interruptionRecovery = try values.decode(WorkflowResult.self, forKey: .interruptionRecovery)
        videoLaunch = try values.decode(WorkflowResult.self, forKey: .videoLaunch)
        playback = try values.decode(WorkflowResult.self, forKey: .playback)
        sleepWake = try values.decode(WorkflowResult.self, forKey: .sleepWake)
        videoApp = try values.decode(String.self, forKey: .videoApp)
        adapterTV = try values.decode(String.self, forKey: .adapterTV)
    }
}

@MainActor
struct PhysicalTestReportStore {
    enum StoreError: Error, Equatable {
        case encodedReportTooLarge
    }

    static let storageKey = "drift.physicalTestReport.v1"
    static let maximumEncodedBytes = 16 * 1_024

    private let backend: PreferenceBackend
    private let controllerContext: @MainActor () -> PhysicalTestControllerContext
    private let encoder: (PhysicalTestReportV1) throws -> Data

    init(
        backend: PreferenceBackend = UserDefaults.standard,
        controllerContext: @escaping @MainActor () -> PhysicalTestControllerContext = Self.currentControllerContext,
        encoder: @escaping (PhysicalTestReportV1) throws -> Data = { try $0.canonicalJSONData() }
    ) {
        self.backend = backend
        self.controllerContext = controllerContext
        self.encoder = encoder
    }

    func load() -> PhysicalTestReportV1 {
        guard let data = backend.object(forKey: Self.storageKey) as? Data,
              data.count <= Self.maximumEncodedBytes,
              let report = try? JSONDecoder().decode(PhysicalTestReportV1.self, from: data) else {
            return freshReport()
        }
        return report.normalized()
    }

    func save(_ report: PhysicalTestReportV1) throws {
        let saved = report.saving(controllerContext: controllerContext())
        let data = try encoder(saved)
        guard data.count <= Self.maximumEncodedBytes else { throw StoreError.encodedReportTooLarge }
        backend.set(data, forKey: Self.storageKey)
    }

    func reset() {
        backend.removeObject(forKey: Self.storageKey)
    }

    private func freshReport() -> PhysicalTestReportV1 {
        let context = controllerContext()
        return PhysicalTestReportV1(controllerClass: context.controllerClass, controllerOS: context.controllerOS)
    }

    private static func currentControllerContext() -> PhysicalTestControllerContext {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return PhysicalTestControllerContext(
            controllerClass: UIDevice.current.userInterfaceIdiom == .pad ? .ipad : .iphone,
            controllerOS: NumericOSVersion(
                major: UInt16(clamping: os.majorVersion),
                minor: UInt16(clamping: os.minorVersion),
                patch: UInt16(clamping: os.patchVersion)
            )
        )
    }
}
