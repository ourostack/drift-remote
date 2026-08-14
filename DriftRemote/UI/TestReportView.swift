import SwiftUI
import UniformTypeIdentifiers

struct TestReportView: View {
    @ObservedObject var coordinator: RemoteCoordinator
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReset = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                controllerSection
                targetSection
                workflowSection
                notesSection
                whatWorksSection
                actions
            }
            .padding(20)
        }
        .background(DriftStyle.background)
        .foregroundStyle(DriftStyle.textPrimary)
        .navigationTitle("Test Report")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .confirmationDialog("Reset the test report?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset Report", role: .destructive) { coordinator.resetPhysicalReport() }
            Button("Keep Report", role: .cancel) {}
        }
    }

    private var controllerSection: some View {
        ReportCard(title: "This controller") {
            LabeledContent("Device", value: coordinator.physicalReport.controllerClass.label)
            LabeledContent("iOS", value: coordinator.physicalReport.controllerOS.displayValue)
        }
    }

    private var targetSection: some View {
        ReportCard(title: "What you tested") {
            Picker("Target", selection: binding(\.targetClass)) {
                ForEach(TargetDeviceClass.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .accessibilityIdentifier("report.targetClass")

            Picker("Association", selection: binding(\.association)) {
                ForEach(AssociationKind.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .accessibilityIdentifier("report.association")

            Picker("Apple Account observation", selection: binding(\.accountCorrelation)) {
                ForEach(AccountCorrelation.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .accessibilityIdentifier("report.accountCorrelation")

            HStack(spacing: 8) {
                targetOSField("Major", component: 0)
                targetOSField("Minor", component: 1)
                targetOSField("Patch", component: 2)
            }
            Text("Target OS is optional. Leave all three blank if unknown.")
                .font(.driftRounded(.caption))
                .foregroundStyle(DriftStyle.textSecondary)
        }
    }

    private var workflowSection: some View {
        ReportCard(title: "Hotel workflow") {
            workflowPicker("Connect", keyPath: \.connect)
            workflowPicker("Reconnect", keyPath: \.reconnect)
            workflowPicker("Interruption recovery", keyPath: \.interruptionRecovery)
            workflowPicker("Launch video", keyPath: \.videoLaunch)
            workflowPicker("Playback", keyPath: \.playback)
            workflowPicker("Sleep and wake", keyPath: \.sleepWake)
        }
    }

    private var notesSection: some View {
        ReportCard(title: "Optional context") {
            Text("These two fields are user-provided. Don’t enter names, account details, or other personal information.")
                .font(.driftRounded(.caption))
                .foregroundStyle(DriftStyle.warning)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("report.userWarning")

            TextField("Video app", text: binding(\.videoApp))
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("report.videoApp")
            Text("Up to 80 characters")
                .font(.driftRounded(.caption2))
                .foregroundStyle(DriftStyle.textSecondary)
                .accessibilityIdentifier("report.videoApp.limit")
            TextField("Adapter / TV", text: binding(\.adapterTV))
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("report.adapterTV")
            Text("Up to 160 characters")
                .font(.driftRounded(.caption2))
                .foregroundStyle(DriftStyle.textSecondary)
                .accessibilityIdentifier("report.adapterTV.limit")
        }
    }

    private var whatWorksSection: some View {
        ReportCard(title: "What Works snapshot") {
            ForEach(CompatibilityCheck.allCases, id: \.self) { check in
                LabeledContent(check.reportLabel, value: (coordinator.compatibility[check] ?? .unverified).reportLabel)
                    .accessibilityIdentifier("report.whatWorks.\(check.rawValue)")
            }
            Text("Read-only here. Change results from What Works in Connection Help.")
                .font(.driftRounded(.caption))
                .foregroundStyle(DriftStyle.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var actions: some View {
        VStack(spacing: 10) {
            if let transferItem {
                ShareLink(
                    item: transferItem,
                    preview: SharePreview("Drift Remote Test Report", image: Image(systemName: "doc.text"))
                ) {
                    Label("Share Test Report", systemImage: "square.and.arrow.up")
                        .font(.driftRounded(.body, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .tint(DriftStyle.textPrimary)
                .foregroundStyle(DriftStyle.background)
                .accessibilityIdentifier("report.share")
            }

            Button("Reset Test Report", role: .destructive) { confirmReset = true }
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityIdentifier("report.reset")

            if let reportErrorMessage = coordinator.reportErrorMessage {
                Text(reportErrorMessage)
                    .font(.driftRounded(.caption))
                    .foregroundStyle(DriftStyle.error)
                    .accessibilityIdentifier("report.error")
            }
        }
    }

    private func workflowPicker(
        _ title: String,
        keyPath: WritableKeyPath<PhysicalTestReportV1, WorkflowResult>
    ) -> some View {
        Picker(title, selection: binding(keyPath)) {
            ForEach(WorkflowResult.allCases, id: \.self) { Text($0.label).tag($0) }
        }
    }

    private func targetOSField(_ title: String, component: Int) -> some View {
        TextField(title, text: targetOSBinding(component))
            .keyboardType(.numberPad)
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel("Target OS \(title.lowercased())")
            .accessibilityIdentifier("report.targetOS.\(title.lowercased())")
    }

    private func binding<Value>(
        _ keyPath: WritableKeyPath<PhysicalTestReportV1, Value>
    ) -> Binding<Value> {
        Binding(
            get: { coordinator.physicalReport[keyPath: keyPath] },
            set: { value in
                var report = coordinator.physicalReport
                report[keyPath: keyPath] = value
                coordinator.savePhysicalReport(report)
            }
        )
    }

    private func targetOSBinding(_ component: Int) -> Binding<String> {
        Binding(
            get: {
                guard case let .version(version) = coordinator.physicalReport.targetOS else { return "" }
                return String([version.major, version.minor, version.patch][component])
            },
            set: { value in
                var report = coordinator.physicalReport
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    report.targetOS = .unknown
                } else if let parsed = UInt16(trimmed) {
                    let prior: NumericOSVersion = if case let .version(version) = report.targetOS {
                        version
                    } else {
                        NumericOSVersion(major: 0, minor: 0, patch: 0)
                    }
                    let parts = [prior.major, prior.minor, prior.patch]
                    report.targetOS = .version(.init(
                        major: component == 0 ? parsed : parts[0],
                        minor: component == 1 ? parsed : parts[1],
                        patch: component == 2 ? parsed : parts[2]
                    ))
                }
                coordinator.savePhysicalReport(report)
            }
        )
    }

    private var transferItem: LocalReportTransferItem? {
        guard let bundle = coordinator.localTestReportBundle(),
              let item = try? bundle.shareItem(format: .json) else { return nil }
        return LocalReportTransferItem(item: item)
    }
}

struct DiagnosticsView: View {
    @ObservedObject var coordinator: RemoteCoordinator
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClear = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ReportCard(title: "Automatic diagnostics") {
                    Text("Generated locally from bounded connection state. No device name, identifier, or Apple Account is collected.")
                        .font(.driftRounded(.caption))
                        .foregroundStyle(DriftStyle.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(diagnosticPreview)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(DriftStyle.textSecondary)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("diagnostics.preview")
                }

                if let transferItem {
                    ShareLink(
                        item: transferItem,
                        preview: SharePreview("Drift Remote Diagnostics", image: Image(systemName: "waveform.path.ecg"))
                    ) {
                        Label("Share Diagnostics", systemImage: "square.and.arrow.up")
                            .font(.driftRounded(.body, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DriftStyle.textPrimary)
                    .foregroundStyle(DriftStyle.background)
                    .accessibilityIdentifier("diagnostics.share")
                }

                Button("Clear Diagnostics", role: .destructive) { confirmClear = true }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("diagnostics.clear")
            }
            .padding(20)
        }
        .background(DriftStyle.background)
        .foregroundStyle(DriftStyle.textPrimary)
        .navigationTitle("Diagnostics")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .confirmationDialog("Clear diagnostics?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear Diagnostics", role: .destructive) { coordinator.clearDiagnostics() }
            Button("Keep Diagnostics", role: .cancel) {}
        }
    }

    private var diagnosticPreview: String {
        _ = coordinator.diagnosticsRevision
        guard let data = try? coordinator.localDiagnosticsReport().canonicalJSONData() else { return "Unavailable" }
        return String(decoding: data, as: UTF8.self)
    }

    private var transferItem: LocalReportTransferItem? {
        _ = coordinator.diagnosticsRevision
        guard let item = coordinator.localDiagnosticsShareItem() else { return nil }
        return LocalReportTransferItem(item: item)
    }
}

private struct ReportCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.driftRounded(.headline, weight: .semibold))
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DriftStyle.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(DriftStyle.stroke, lineWidth: 1))
    }
}

struct LocalReportTransferItem: Transferable, Sendable {
    let item: LocalReportShareItem

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { value in
            SentTransferredFile(try value.writeFile(in: .temporaryDirectory))
        }
    }

    func writeFile(in parentDirectory: URL) throws -> URL {
        let directory = parentDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: item.filename)
        try item.data.write(to: file, options: .atomic)
        return file
    }
}

private extension ControllerDeviceClass {
    var label: String { self == .iphone ? "iPhone" : "iPad" }
}

private extension TargetDeviceClass {
    var label: String {
        switch self {
        case .iphone: "iPhone"
        case .ipad: "iPad"
        case .unknown: "Unknown"
        }
    }
}

private extension AccountCorrelation {
    var label: String {
        switch self {
        case .same: "Same"
        case .different: "Different"
        case .unknown: "Unknown"
        }
    }
}

private extension AssociationKind {
    var label: String {
        switch self {
        case .fresh: "Fresh"
        case .returning: "Returning"
        case .unknown: "Unknown"
        }
    }
}

private extension WorkflowResult {
    var label: String {
        switch self {
        case .worked: "Worked"
        case .failed: "Failed"
        case .unknown: "Unknown"
        }
    }
}

private extension CompatibilityCheck {
    var reportLabel: String {
        switch self {
        case .pointer: "Pointer"
        case .click: "Click"
        case .drag: "Drag"
        case .scroll: "Scroll"
        case .back: "Back"
        case .home: "Home"
        case .playPause: "Play/Pause"
        }
    }
}

private extension CompatibilityResult {
    var reportLabel: String {
        switch self {
        case .unverified: "Not tested"
        case .passed: "Worked"
        case .failed: "Didn’t work"
        }
    }
}

private extension NumericOSVersion {
    var displayValue: String { "\(major).\(minor).\(patch)" }
}
