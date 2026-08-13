import Foundation

struct AutomaticDiagnosticReportV1: Equatable, Codable, Sendable {
    let schemaVersion: UInt8
    let appVersion: String
    let buildNumber: String
    let controllerClass: ControllerDeviceClass
    let controllerOS: NumericOSVersion
    let snapshot: HIDConnectionSnapshotV1
    let history: [HIDDiagnosticEntry]

    init(
        appVersion: String,
        buildNumber: String,
        controllerClass: ControllerDeviceClass,
        controllerOS: NumericOSVersion,
        snapshot: HIDConnectionSnapshotV1,
        history: [HIDDiagnosticEntry]
    ) {
        schemaVersion = 1
        self.appVersion = String(appVersion.prefix(32))
        self.buildNumber = String(buildNumber.prefix(32))
        self.controllerClass = controllerClass
        self.controllerOS = controllerOS
        self.snapshot = snapshot
        self.history = Array(history.sorted { $0.sequence < $1.sequence }.suffix(32))
    }

    func canonicalJSONData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}

struct CompatibilityReportEntry: Equatable, Codable, Sendable {
    let check: CompatibilityCheck
    let result: CompatibilityResult
}

struct UserProvidedTestObservationsV1: Equatable, Codable, Sendable {
    let physical: PhysicalTestReportV1
    let compatibility: [CompatibilityReportEntry]
}

struct LocalTestReportBundle: Equatable, Codable, Sendable {
    let schemaVersion: UInt8
    let userProvidedObservations: UserProvidedTestObservationsV1
    let automaticDiagnostics: AutomaticDiagnosticReportV1

    init(
        physical: PhysicalTestReportV1,
        compatibility: [CompatibilityCheck: CompatibilityResult],
        automatic: AutomaticDiagnosticReportV1
    ) {
        schemaVersion = 1
        userProvidedObservations = UserProvidedTestObservationsV1(
            physical: physical.normalized(),
            compatibility: CompatibilityCheck.allCases.map {
                CompatibilityReportEntry(check: $0, result: compatibility[$0] ?? .unverified)
            }
        )
        automaticDiagnostics = automatic
    }

    func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    func textData() throws -> Data {
        let physicalJSON = try Self.utf8String(userProvidedObservations.physical.canonicalJSONData())
        let automaticJSON = try Self.utf8String(automaticDiagnostics.canonicalJSONData())
        let compatibility = userProvidedObservations.compatibility
            .map { "\($0.check.rawValue): \($0.result.rawValue)" }
            .joined(separator: "\n")
        let text = """
        DRIFT REMOTE TEST REPORT

        USER-PROVIDED OBSERVATIONS
        \(physicalJSON)

        COMPATIBILITY RESULTS
        \(compatibility)

        AUTOMATIC DIAGNOSTICS
        \(automaticJSON)
        """
        return Data(text.utf8)
    }

    func shareItem(format: LocalReportShareFormat) throws -> LocalReportShareItem {
        switch format {
        case .json:
            LocalReportShareItem(filename: "Drift-Remote-Test-Report.json", data: try jsonData())
        case .text:
            LocalReportShareItem(filename: "Drift-Remote-Test-Report.txt", data: try textData())
        }
    }

    private static func utf8String(_ data: Data) throws -> String {
        guard let value = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        return value
    }
}

enum LocalReportShareFormat: Sendable {
    case json
    case text
}

struct LocalReportShareItem: Equatable, Sendable {
    let filename: String
    let data: Data
}
