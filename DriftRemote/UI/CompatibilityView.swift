import SwiftUI

struct CompatibilityView: View {
    @ObservedObject var coordinator: RemoteCoordinator
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReset = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(CompatibilityCheck.allCases, id: \.self) { check in
                        CompatibilityRow(
                            check: check,
                            result: coordinator.compatibility[check] ?? .unverified,
                            select: { coordinator.setCompatibility($0, for: check) }
                        )
                    }

                    Text("Saved only on this device.")
                        .font(.system(size: 13, design: .rounded))
                        .foregroundStyle(DriftStyle.textSecondary)
                        .padding(.top, 12)

                    Button("Reset results", role: .destructive) { confirmReset = true }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .accessibilityIdentifier("compatibility.reset")
                }
                .padding(20)
            }
            .background(DriftStyle.background)
            .navigationTitle("What works")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("compatibility.sheet")
        .confirmationDialog("Reset compatibility results?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset", role: .destructive) { coordinator.resetCompatibility() }
            Button("Keep Results", role: .cancel) {}
        }
    }
}

private struct CompatibilityRow: View {
    let check: CompatibilityCheck
    let result: CompatibilityResult
    let select: (CompatibilityResult) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(DriftStyle.textPrimary)
                    Text(subtitle)
                        .font(.system(size: 13, design: .rounded))
                        .foregroundStyle(DriftStyle.textSecondary)
                }
                Spacer()
                Text(result.label)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(resultColor)
                    .multilineTextAlignment(.trailing)
            }
            HStack(spacing: 8) {
                ResultButton(title: "Worked", selected: result == .passed) { select(.passed) }
                    .accessibilityIdentifier("compatibility.\(check.rawValue).passed")
                    .accessibilityLabel("Mark \(title) as worked")
                ResultButton(title: "Didn’t work", selected: result == .failed) { select(.failed) }
                    .accessibilityIdentifier("compatibility.\(check.rawValue).failed")
                    .accessibilityLabel("Mark \(title) as didn’t work")
            }
        }
        .padding(16)
        .background(DriftStyle.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(DriftStyle.stroke, lineWidth: 1))
    }

    private var title: String {
        switch check {
        case .pointer: "Pointer"
        case .click: "Click"
        case .drag: "Drag"
        case .back: "Back"
        case .home: "Home"
        case .playPause: "Play/Pause"
        }
    }

    private var subtitle: String {
        switch check {
        case .pointer, .click: "Bluetooth pointer"
        case .drag: "Hold, then move"
        case .back: "Escape • Beta"
        case .home: "Consumer AC Home • Beta"
        case .playPause: "Consumer play/pause • Beta"
        }
    }

    private var resultColor: Color {
        switch result {
        case .unverified: DriftStyle.textSecondary
        case .passed: DriftStyle.connected
        case .failed: DriftStyle.error
        }
    }
}

private struct ResultButton: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(selected ? DriftStyle.background : DriftStyle.textPrimary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(selected ? DriftStyle.textPrimary : DriftStyle.surfacePressed)
                .clipShape(Capsule())
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
