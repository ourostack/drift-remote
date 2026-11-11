import SwiftUI

struct PairingHelpView: View {
    @Binding var target: TargetKind
    @ObservedObject var coordinator: RemoteCoordinator
    /// Closes the iPad inspector column; a sheet closes through `dismiss`.
    var close: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    PairingTargetSelector(selection: $target)

                    if target == .iphone {
                        Text("First turn on Settings › Accessibility › Touch › AssistiveTouch on the iPhone you want to control.")
                            .font(.driftRounded(.body))
                            .foregroundStyle(DriftStyle.warning)
                    }

                    VStack(spacing: 16) {
                        PairingStep(number: 1, text: "Keep Drift open on this device.")
                        PairingStep(number: 2, text: "Wake and unlock the \(target.label) you want to control. Drift may connect automatically.")
                        PairingStep(number: 3, text: "If it doesn’t, open Settings › Bluetooth there and choose Drift Remote.")
                    }

                    Divider().overlay(DriftStyle.stroke)

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Still not connecting?")
                            .font(.driftRounded(.headline, weight: .semibold))
                        Text("Wake the other device and reopen Drift. If it still doesn’t connect, forget Drift Remote in Bluetooth Settings, toggle Bluetooth, then try again.")
                            .font(.driftRounded(.body))
                            .foregroundStyle(DriftStyle.textSecondary)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Test & Support")
                            .font(.driftRounded(.headline, weight: .semibold))

                        VStack(spacing: 8) {
                            NavigationLink {
                                CompatibilityView(coordinator: coordinator)
                            } label: {
                                HelpDestinationLabel(title: "What Works", symbol: "checkmark.circle")
                            }
                            .accessibilityIdentifier("pairing.whatWorks")

                            NavigationLink {
                                TestReportView(coordinator: coordinator)
                            } label: {
                                HelpDestinationLabel(title: "Test Report", symbol: "doc.text")
                            }
                            .accessibilityIdentifier("pairing.report")

                            NavigationLink {
                                DiagnosticsView(coordinator: coordinator)
                            } label: {
                                HelpDestinationLabel(title: "Diagnostics", symbol: "waveform.path.ecg")
                            }
                            .accessibilityIdentifier("pairing.diagnostics")
                        }
                    }
                }
                .padding(24)
            }
            .background(DriftStyle.background)
            .foregroundStyle(DriftStyle.textPrimary)
            .navigationTitle("Connection Help")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { if let close { close() } else { dismiss() } }
                }
            }
        }
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("pairing.sheet")
    }
}

private struct PairingTargetSelector: View {
    @Binding var selection: TargetKind

    var body: some View {
        HStack(spacing: 2) {
            ForEach(TargetKind.allCases, id: \.self) { target in
                Button {
                    selection = target
                } label: {
                    Text(target.label)
                        .font(.driftRounded(.subheadline, weight: .semibold))
                        .foregroundStyle(target == selection ? DriftStyle.background : DriftStyle.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(target == selection ? DriftStyle.textPrimary : Color.clear)
                        .clipShape(Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pairing.target.\(target.rawValue)")
                .accessibilityAddTraits(target == selection ? .isSelected : [])
            }
        }
        .padding(2)
        .background(DriftStyle.surfacePressed)
        .clipShape(Capsule())
        .overlay(Capsule().stroke(DriftStyle.stroke, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pairing.target")
        .accessibilityLabel("Target device")
    }
}

private struct HelpDestinationLabel: View {
    let title: String
    let symbol: String

    var body: some View {
        HStack {
            Image(systemName: symbol)
            Text(title)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(DriftStyle.textSecondary)
        }
        .font(.driftRounded(.body, weight: .semibold))
        .foregroundStyle(DriftStyle.textPrimary)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 50)
        .background(DriftStyle.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(DriftStyle.stroke, lineWidth: 1))
    }
}

private struct PairingStep: View {
    let number: Int
    let text: String
    @ScaledMetric(relativeTo: .body) private var badgeSize = 28

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Text("\(number)")
                .font(.driftRounded(.caption, weight: .bold))
                .foregroundStyle(DriftStyle.background)
                .frame(width: badgeSize, height: badgeSize)
                .background(DriftStyle.textPrimary)
                .clipShape(Circle())
            Text(text)
                .font(.driftRounded(.body))
                .foregroundStyle(DriftStyle.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
    }
}
