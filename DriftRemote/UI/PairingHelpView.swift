import SwiftUI

struct PairingHelpView: View {
    @Binding var target: TargetKind
    let onCompatibility: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Picker("Target", selection: $target) {
                        ForEach(TargetKind.allCases, id: \.self) { target in
                            Text(target.label).tag(target)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("pairing.target")

                    if target == .iphone {
                        Text("First turn on Settings › Accessibility › Touch › AssistiveTouch on the iPhone you want to control.")
                            .font(.system(size: 16, design: .rounded))
                            .foregroundStyle(DriftStyle.warning)
                    }

                    VStack(spacing: 16) {
                        PairingStep(number: 1, text: "Keep Drift open on this device.")
                        PairingStep(number: 2, text: "On the \(target.label) you want to control, open Settings › Bluetooth.")
                        PairingStep(number: 3, text: "Choose Drift Remote, then return to your video app.")
                    }

                    Divider().overlay(DriftStyle.stroke)

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Still not connecting?")
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                        Text("On the other device, forget Drift Remote in Bluetooth settings. Turn Bluetooth off and back on, reopen Drift here, then pair again.")
                            .font(.system(size: 16, design: .rounded))
                            .foregroundStyle(DriftStyle.textSecondary)
                    }

                    Button("Compatibility") { onCompatibility() }
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(DriftStyle.accent)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityIdentifier("pairing.compatibility")
                }
                .padding(24)
            }
            .background(DriftStyle.background)
            .foregroundStyle(DriftStyle.textPrimary)
            .navigationTitle("Pair another device")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("pairing.sheet")
    }
}

private struct PairingStep: View {
    let number: Int
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Text("\(number)")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(DriftStyle.background)
                .frame(width: 28, height: 28)
                .background(DriftStyle.textPrimary)
                .clipShape(Circle())
            Text(text)
                .font(.system(size: 16, design: .rounded))
                .foregroundStyle(DriftStyle.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
    }
}
