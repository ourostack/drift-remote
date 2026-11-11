import SwiftUI
import UniformTypeIdentifiers

struct TestReportView: View {
    @ObservedObject var coordinator: RemoteCoordinator
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var confirmReset: Bool
    @State private var targetOSDraft: TargetOSDraft
    @State private var videoAppDraft: String
    @State private var adapterTVDraft: String
    @State private var notePersistenceGeneration: UInt = 0
    @FocusState private var focusedNote: ReportNoteField?

    init(coordinator: RemoteCoordinator) {
        self.coordinator = coordinator
        _confirmReset = State(initialValue: false)
        _targetOSDraft = State(initialValue: TargetOSDraft(coordinator.physicalReport.targetOS))
        _videoAppDraft = State(initialValue: coordinator.physicalReport.videoApp)
        _adapterTVDraft = State(initialValue: coordinator.physicalReport.adapterTV)
    }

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
        .accessibilityIdentifier("report.scroll")
        .scrollDismissesKeyboard(.immediately)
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
            Button("Reset Report", role: .destructive) { resetReport() }
            Button("Keep Report", role: .cancel) {}
        }
        .onChange(of: coordinator.physicalReport.targetOS) { _, targetOS in
            targetOSDraft = TargetOSDraft(targetOS)
        }
        .onChange(of: focusedNote) { previous, current in
            guard previous != nil, previous != current else { return }
            if current == nil {
                scheduleNotePersistence()
            } else {
                notePersistenceGeneration &+= 1
                persistNoteDrafts()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase != .active else { return }
            notePersistenceGeneration &+= 1
            persistNoteDrafts()
        }
        .onDisappear {
            notePersistenceGeneration &+= 1
            persistNoteDrafts()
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
            ReportFieldRow(title: "Target", labelIdentifier: "report.targetClass.label") {
                ReportChoiceMenu(
                    title: "Target",
                    identifier: "report.targetClass",
                    selection: binding(\.targetClass),
                    options: TargetDeviceClass.allCases,
                    optionLabel: { $0.label }
                )
            }

            ReportFieldRow(title: "Association", labelIdentifier: "report.association.label") {
                ReportChoiceMenu(
                    title: "Association",
                    identifier: "report.association",
                    selection: binding(\.association),
                    options: AssociationKind.allCases,
                    optionLabel: { $0.label }
                )
            }

            ReportFieldRow(
                title: "Apple Account observation",
                labelIdentifier: "report.accountCorrelation.label"
            ) {
                ReportChoiceMenu(
                    title: "Apple Account observation",
                    identifier: "report.accountCorrelation",
                    selection: binding(\.accountCorrelation),
                    options: AccountCorrelation.allCases,
                    optionLabel: { $0.label }
                )
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Target OS")
                    .font(.driftRounded(.subheadline, weight: .medium))
                    .accessibilityIdentifier("report.targetOS.label")

                if TestReportLayout.stacksFields(for: dynamicTypeSize) {
                    VStack(spacing: 10) {
                        targetOSField("Major", component: 0)
                        targetOSField("Minor", component: 1)
                        targetOSField("Patch", component: 2)
                    }
                } else {
                    HStack(spacing: 8) {
                        targetOSField("Major", component: 0)
                        targetOSField("Minor", component: 1)
                        targetOSField("Patch", component: 2)
                    }
                }
            }
            Text("Target OS is optional. Leave all three blank if unknown.")
                .font(.driftRounded(.caption))
                .foregroundStyle(DriftStyle.textSecondary)
        }
    }

    private var workflowSection: some View {
        ReportCard(title: "Hotel workflow") {
            workflowPicker("Connect", identifier: "connect", keyPath: \.connect)
            workflowPicker("Reconnect", identifier: "reconnect", keyPath: \.reconnect)
            workflowPicker(
                "Interruption recovery",
                identifier: "interruptionRecovery",
                keyPath: \.interruptionRecovery
            )
            workflowPicker("Launch video", identifier: "videoLaunch", keyPath: \.videoLaunch)
            workflowPicker("Playback", identifier: "playback", keyPath: \.playback)
            workflowPicker("Sleep and wake", identifier: "sleepWake", keyPath: \.sleepWake)
        }
    }

    private var notesSection: some View {
        ReportCard(title: "Optional context") {
            Text("These two fields are user-provided. Don’t enter names, account details, or other personal information.")
                .font(.driftRounded(.caption))
                .foregroundStyle(DriftStyle.warning)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("report.userWarning")

            TextField("Video app", text: boundedDraftBinding($videoAppDraft, limit: 80))
                .textFieldStyle(ReportTextFieldStyle())
                .focused($focusedNote, equals: .videoApp)
                .onSubmit { persistNoteDrafts() }
                .accessibilityIdentifier("report.videoApp")
                .accessibilityLabel("Video app")
            Text("Up to 80 characters")
                .font(.driftRounded(.caption2))
                .foregroundStyle(DriftStyle.textSecondary)
                .accessibilityIdentifier("report.videoApp.limit")
            TextField("Adapter / TV", text: boundedDraftBinding($adapterTVDraft, limit: 160))
                .textFieldStyle(ReportTextFieldStyle())
                .focused($focusedNote, equals: .adapterTV)
                .onSubmit { persistNoteDrafts() }
                .accessibilityIdentifier("report.adapterTV")
                .accessibilityLabel("Adapter or TV")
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
        let currentTransferItem = transferItem
        return VStack(spacing: 10) {
            if let currentTransferItem {
                ShareLink(
                    item: currentTransferItem,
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

            Button(role: .destructive) { confirmReset = true } label: {
                Text("Reset Test Report")
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
                .accessibilityIdentifier("report.reset")

            if let reportErrorMessage = coordinator.reportErrorMessage {
                Text(reportErrorMessage)
                    .font(.driftRounded(.caption))
                    .foregroundStyle(DriftStyle.error)
                    .accessibilityIdentifier("report.error")
            }
        }
        .overlay(alignment: .topLeading) {
            debugSharePreview(currentTransferItem)
        }
    }

    private func workflowPicker(
        _ title: String,
        identifier: String,
        keyPath: WritableKeyPath<PhysicalTestReportV1, WorkflowResult>
    ) -> some View {
        ReportFieldRow(title: title, labelIdentifier: "report.workflow.\(identifier).label") {
            ReportChoiceMenu(
                title: title,
                identifier: "report.workflow.\(identifier)",
                selection: binding(keyPath),
                options: WorkflowResult.allCases,
                optionLabel: { $0.label }
            )
        }
    }

    private func targetOSField(_ title: String, component: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.driftRounded(.caption, weight: .medium))
                .foregroundStyle(DriftStyle.textSecondary)
                .accessibilityIdentifier("report.targetOS.\(title.lowercased()).label")
            TextField(title, text: targetOSBinding(component))
                .keyboardType(.numberPad)
                .textFieldStyle(ReportTextFieldStyle())
                .accessibilityLabel("Target OS \(title.lowercased())")
                .accessibilityIdentifier("report.targetOS.\(title.lowercased())")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
            get: { targetOSDraft.components[component] },
            set: { value in
                guard let targetOS = targetOSDraft.update(component: component, value: value) else { return }
                var report = coordinator.physicalReport
                report.targetOS = targetOS
                coordinator.savePhysicalReport(report)
            }
        )
    }

    private func boundedDraftBinding(_ draft: Binding<String>, limit: Int) -> Binding<String> {
        Binding(
            get: { draft.wrappedValue },
            set: { draft.wrappedValue = String($0.prefix(limit)) }
        )
    }

    private func persistNoteDrafts() {
        var report = coordinator.physicalReport
        guard report.videoApp != videoAppDraft || report.adapterTV != adapterTVDraft else { return }
        report.videoApp = videoAppDraft
        report.adapterTV = adapterTVDraft
        coordinator.savePhysicalReport(report)
        guard coordinator.reportErrorMessage == nil else { return }
        videoAppDraft = coordinator.physicalReport.videoApp
        adapterTVDraft = coordinator.physicalReport.adapterTV
    }

    private func scheduleNotePersistence() {
        let generation = notePersistenceGeneration
        Task { @MainActor in
            await Task.yield()
            guard notePersistenceGeneration == generation else { return }
            persistNoteDrafts()
        }
    }

    private func resetReport() {
        notePersistenceGeneration &+= 1
        coordinator.resetPhysicalReport()
        targetOSDraft = TargetOSDraft(coordinator.physicalReport.targetOS)
        videoAppDraft = coordinator.physicalReport.videoApp
        adapterTVDraft = coordinator.physicalReport.adapterTV
    }

    private var transferItem: LocalReportTransferItem? {
        var report = coordinator.physicalReport
        report.targetOS = targetOSDraft.valueForExport
        report.videoApp = videoAppDraft
        report.adapterTV = adapterTVDraft
        let bundle = LocalTestReportBundle(
            physical: report,
            compatibility: coordinator.compatibility,
            automatic: coordinator.localDiagnosticsReport()
        )
        guard let item = try? bundle.shareItem(format: .json) else { return nil }
        return LocalReportTransferItem(item: item)
    }

    @ViewBuilder private func debugSharePreview(_ transferItem: LocalReportTransferItem?) -> some View {
        #if DEBUG
        if let transferItem {
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityIdentifier("report.share.preview")
                .accessibilityValue(String(decoding: transferItem.item.data, as: UTF8.self))
        }
        #else
        EmptyView()
        #endif
    }
}

enum TestReportLayout {
    static func stacksFields(for dynamicTypeSize: DynamicTypeSize) -> Bool {
        dynamicTypeSize.isAccessibilitySize
    }
}

private enum ReportNoteField: Hashable {
    case videoApp
    case adapterTV
}

struct TargetOSDraft: Equatable {
    private(set) var components: [String]

    var valueForExport: TargetOSVersion { resolvedValue ?? .unknown }

    init(_ targetOS: TargetOSVersion) {
        switch targetOS {
        case .unknown:
            components = ["", "", ""]
        case let .version(version):
            components = [String(version.major), String(version.minor), String(version.patch)]
        }
    }

    mutating func update(component: Int, value: String) -> TargetOSVersion? {
        components[component] = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return resolvedValue
    }

    private var resolvedValue: TargetOSVersion? {
        if components.allSatisfy(\.isEmpty) { return .unknown }
        guard let major = UInt16(components[0]),
              let minor = UInt16(components[1]),
              let patch = UInt16(components[2]) else { return nil }
        return .version(NumericOSVersion(
            major: major,
            minor: minor,
            patch: patch
        ))
    }
}

struct DiagnosticsView: View {
    @ObservedObject var coordinator: RemoteCoordinator
    /// Closes the iPad inspector column; a sheet or a pushed page closes through `dismiss`.
    let close: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClear: Bool
    @State private var rawDiagnosticsExpanded: Bool

    init(coordinator: RemoteCoordinator, close: (() -> Void)? = nil) {
        self.coordinator = coordinator
        self.close = close
        _confirmClear = State(initialValue: false)
        _rawDiagnosticsExpanded = State(initialValue: false)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ReportCard(title: "Automatic diagnostics") {
                    Text("Generated locally from bounded connection state. No device name, identifier, or Apple Account is collected.")
                        .font(.driftRounded(.caption))
                        .foregroundStyle(DriftStyle.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(diagnosticAccessibilitySummary)
                        .font(.driftRounded(.body))
                        .foregroundStyle(DriftStyle.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("diagnostics.preview")
                        .accessibilityLabel("Diagnostic summary")
                        .accessibilityValue(diagnosticAccessibilitySummary)

                    Button { rawDiagnosticsExpanded.toggle() } label: {
                        HStack {
                            Text("Raw diagnostic data")
                                .font(.driftRounded(.body, weight: .medium))
                            Spacer()
                            Image(systemName: rawDiagnosticsExpanded ? "chevron.up" : "chevron.down")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(DriftStyle.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("diagnostics.raw.toggle")
                    .accessibilityLabel("Raw diagnostic data")
                    .accessibilityValue(rawDiagnosticsExpanded ? "Expanded" : "Collapsed")

                    if rawDiagnosticsExpanded {
                        Text(diagnosticPreview)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(DriftStyle.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                            .accessibilityIdentifier("diagnostics.raw")
                            .accessibilityLabel("Raw diagnostic data")
                            .accessibilityValue(diagnosticPreview)
                    }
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

                Button(role: .destructive) { confirmClear = true } label: {
                    Text("Clear Diagnostics")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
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
                Button("Done") { if let close { close() } else { dismiss() } }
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

    private var diagnosticAccessibilitySummary: String {
        _ = coordinator.diagnosticsRevision
        return coordinator.localDiagnosticsReport().accessibilitySummary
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

private struct ReportFieldRow<Control: View>: View {
    let title: String
    let labelIdentifier: String
    @ViewBuilder let control: Control
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if TestReportLayout.stacksFields(for: dynamicTypeSize) {
            VStack(alignment: .leading, spacing: 4) {
                fieldLabel
                control
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            HStack(alignment: .center, spacing: 12) {
                fieldLabel
                Spacer(minLength: 8)
                control
            }
        }
    }

    private var fieldLabel: some View {
        Text(title)
            .font(.driftRounded(.subheadline, weight: .medium))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(labelIdentifier)
    }
}

private struct ReportChoiceMenu<Value: Hashable>: View {
    let title: String
    let identifier: String
    @Binding var selection: Value
    let options: [Value]
    let optionLabel: (Value) -> String

    var body: some View {
        Menu {
            ForEach(options, id: \.self) { option in
                Button(optionLabel(option)) { selection = option }
            }
        } label: {
            HStack(spacing: 6) {
                Text(optionLabel(selection))
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
            }
            .font(.driftRounded(.body))
            .foregroundStyle(DriftStyle.textPrimary)
            .frame(minWidth: 112, minHeight: 44, alignment: .trailing)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("\(title), \(optionLabel(selection))")
        .accessibilityIdentifier(identifier)
    }
}

private struct ReportTextFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .font(.driftRounded(.body))
            .foregroundStyle(DriftStyle.textPrimary)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(DriftStyle.surfacePressed)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(DriftStyle.stroke, lineWidth: 1)
            )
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
