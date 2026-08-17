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

    var accessibilitySummary: String {
        [
            bluetoothAccessibilitySummary,
            serviceAccessibilitySummary,
            targetAccessibilitySummary,
            snapshot.acceptsUserInput ? "Input available." : "Input unavailable.",
            historyAccessibilitySummary
        ].joined(separator: " ")
    }

    private var bluetoothAccessibilitySummary: String {
        switch snapshot.managerState {
        case .unknown:
            "Bluetooth status unknown."
        case .resetting:
            "Bluetooth restarting."
        case .unsupported:
            "Bluetooth unsupported."
        case .unauthorized:
            "Bluetooth access not allowed."
        case .poweredOff:
            "Bluetooth off."
        case .poweredOn:
            "Bluetooth on."
        }
    }

    private var serviceAccessibilitySummary: String {
        switch snapshot.databasePhase {
        case .absent:
            "Remote service not installed."
        case .installing:
            "Remote service setting up."
        case .ready:
            "Remote service ready."
        case .rejected:
            "Remote service unavailable."
        }
    }

    private var targetAccessibilitySummary: String {
        guard snapshot.hasActiveCentral else { return "No target connected." }
        return snapshot.targetControl == .active
            ? "Target connected."
            : "Target connected but paused."
    }

    private var historyAccessibilitySummary: String {
        switch history.count {
        case 0:
            "No recent diagnostic events."
        case 1:
            "1 recent diagnostic event."
        default:
            "\(history.count) recent diagnostic events."
        }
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
        let physical = Self.utf8String(try userProvidedObservations.physical.canonicalJSONData())
        let compatibility = CanonicalJSON.array(userProvidedObservations.compatibility.map {
            Self.utf8String(CanonicalJSON.object([
                ("check", CanonicalJSON.string($0.check.rawValue)),
                ("result", CanonicalJSON.string($0.result.rawValue))
            ]))
        })
        let automatic = Self.utf8String(try automaticDiagnostics.canonicalJSONData())
        return CanonicalJSON.object([
            ("schemaVersion", String(schemaVersion)),
            ("userProvidedObservations", "{\"physical\":\(physical),\"compatibility\":\(compatibility)}"),
            ("automaticDiagnostics", automatic)
        ])
    }

    func textData() throws -> Data {
        let physicalJSON = Self.utf8String(try userProvidedObservations.physical.canonicalJSONData())
        let automaticJSON = Self.utf8String(try automaticDiagnostics.canonicalJSONData())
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

    private static func utf8String(_ data: Data) -> String {
        String(decoding: data, as: UTF8.self)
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
