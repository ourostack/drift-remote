import Foundation

enum HIDManagerState: String, CaseIterable, Codable, Sendable {
    case unknown
    case resetting
    case unsupported
    case unauthorized
    case poweredOff
    case poweredOn
}

enum HIDDatabasePhase: String, CaseIterable, Codable, Sendable {
    case absent
    case installing
    case ready
    case rejected
}

enum HIDDatabaseOrigin: String, CaseIterable, Codable, Sendable {
    case none
    case installed
    case restored
}

enum HIDTargetControl: String, CaseIterable, Codable, Sendable {
    case active
    case suspended
}

enum HIDReportRole: String, CaseIterable, Codable, Sendable {
    case reportMouse
    case bootMouse
    case reportKeyboard
    case bootKeyboard
    case consumer
    case battery

    fileprivate var sortIndex: Int {
        Self.allCases.firstIndex(of: self)!
    }
}

struct HIDConnectionSnapshotV1: Equatable, Codable, Sendable {
    let schemaVersion: UInt8
    let sequence: UInt64
    let connectionEpoch: UInt64
    let databaseGeneration: UInt64
    let managerState: HIDManagerState
    let databasePhase: HIDDatabasePhase
    let databaseOrigin: HIDDatabaseOrigin
    let protocolMode: HIDProtocolMode
    let targetControl: HIDTargetControl
    let isAdvertising: Bool
    let anonymousCentralCount: UInt16
    let hasActiveCentral: Bool
    let activeSubscribedRoles: [HIDReportRole]
    let baselinePendingRoles: [HIDReportRole]
    let capabilities: [RemoteCapability]
    let acceptsUserInput: Bool

    init(
        sequence: UInt64,
        connectionEpoch: UInt64,
        databaseGeneration: UInt64,
        managerState: HIDManagerState,
        databasePhase: HIDDatabasePhase,
        databaseOrigin: HIDDatabaseOrigin,
        protocolMode: HIDProtocolMode,
        targetControl: HIDTargetControl,
        isAdvertising: Bool,
        anonymousCentralCount: UInt16,
        hasActiveCentral: Bool,
        activeSubscribedRoles: [HIDReportRole],
        baselinePendingRoles: [HIDReportRole],
        capabilities: [RemoteCapability],
        acceptsUserInput: Bool
    ) {
        schemaVersion = 1
        self.sequence = sequence
        self.connectionEpoch = connectionEpoch
        self.databaseGeneration = databaseGeneration
        self.managerState = managerState
        self.databasePhase = databasePhase
        self.databaseOrigin = databaseOrigin
        self.protocolMode = protocolMode
        self.targetControl = targetControl
        self.isAdvertising = isAdvertising
        self.anonymousCentralCount = anonymousCentralCount
        self.hasActiveCentral = hasActiveCentral
        self.activeSubscribedRoles = Self.sortedRoles(activeSubscribedRoles)
        self.baselinePendingRoles = Self.sortedRoles(baselinePendingRoles)
        self.capabilities = Self.sortedCapabilities(capabilities)
        self.acceptsUserInput = acceptsUserInput
    }

    func canonicalJSONData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    private static func sortedRoles(_ values: [HIDReportRole]) -> [HIDReportRole] {
        Array(Set(values)).sorted { $0.sortIndex < $1.sortIndex }
    }

    private static func sortedCapabilities(_ values: [RemoteCapability]) -> [RemoteCapability] {
        Array(Set(values)).sorted { $0.sortIndex < $1.sortIndex }
    }
}

extension RemoteCapability {
    fileprivate var sortIndex: Int {
        Self.allCases.firstIndex(of: self)!
    }
}

enum HIDDiagnosticLabel: String, CaseIterable, Codable, Sendable {
    case controllerStarted
    case managerChanged
    case databaseInstallStarted
    case databaseReady
    case databaseRejected
    case restorationAdopted
    case restorationDiscarded
    case subscriptionAdded
    case subscriptionRemoved
    case activeCentralChanged
    case baselineQueued
    case baselineAccepted
    case inputEnabled
    case inputDisabled
    case modeChanged
    case suspended
    case resumed
    case staleWorkDropped
    case dragLocallyNeutralized
    case queueBackpressured
    case controllerStopped
}

enum HIDDiagnosticSemantic: String, Codable, Sendable {
    case motion
    case action
    case requiredNeutral
    case baseline
    case dragPress
    case dragMotion
    case dragRelease
    case takeoverRelease
    case battery
    case serviceCallback
}

struct HIDDiagnosticEntry: Equatable, Codable, Sendable {
    let sequence: UInt64
    let elapsedDeciseconds: UInt32
    let connectionEpoch: UInt64
    let databaseGeneration: UInt64
    let label: HIDDiagnosticLabel
    let role: HIDReportRole?
    let managerState: HIDManagerState?
    let protocolMode: HIDProtocolMode?
    let semantic: HIDDiagnosticSemantic?
    let isActive: Bool?
    let count: UInt16?
}
