import CoreTransferable
import OuroHX
import SwiftUI
import UniformTypeIdentifiers

struct HelpSheet: ViewModifier {
    @Binding var shown: Bool
    @ObservedObject var coordinator: RemoteCoordinator

    func body(content: Content) -> some View {
        content.ouroSheet(isPresented: $shown, title: "Help", detents: [.large], closeLabel: "Close Help") {
            HelpView(coordinator: coordinator)
        }
    }
}

struct HelpView: View {
    @ObservedObject var coordinator: RemoteCoordinator

    private var target: String { coordinator.selectedTarget.label }

    private var trackpad: some View {
        section("On the trackpad") { GestureList(includesDrag: true) }
    }

    private var connect: some View {
        section("Connect") {
            ConnectSteps(coordinator: coordinator)
            words("Connected before, and it won’t come back? On the \(target), open Settings, Bluetooth. If Drift Remote is there, tap the ⓘ beside it, and Forget This Device. Then connect again.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            // Whoever opens Help before connecting is stuck on connecting.
            if coordinator.session.isConnected {
                trackpad
                connect
            } else {
                connect
                trackpad
            }

            if RemoteKey.showKeyboard.isOffered {
                section("\(target)’s keyboard is missing") {
                    words("While Drift is connected, the \(target) may think it has a keyboard already and hide its own.")
                    OuroButton("Bring it back", systemImage: "keyboard", variant: .outline, shape: .pill) {
                        coordinator.perform(.key(.showKeyboard))
                    }
                    .disabled(coordinator.session.availability(for: .showKeyboard) != .available)
                    .accessibilityIdentifier("help.keyboard")
                    if !coordinator.session.isConnected { words("Connect first. If Drift is closed, its keyboard is already back.") }
                }
            }

            section("A button does nothing") {
                words("Each app decides what Back and Play/Pause do. If a button does nothing, use the trackpad.")
                words("Playing through a TV? The volume may only change with the TV’s own remote.")
                words("Type sends keys from a US keyboard, so letters may change if the \(target) uses another layout.")
            }

            section("Private") {
                words("No account, no ads, no tracking. What you type goes to the \(target) and is never kept.")
                ShareLink(item: SupportFile(details: coordinator.supportDetails()), preview: SharePreview("Drift Remote details")) {
                    Label("Send details to support", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.ouro(.outline, shape: .pill))
                .accessibilityIdentifier("help.support")
                words("You choose where it goes. It says how the connection went, not who you are or what you typed.")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("help.content")
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.driftRounded(.title3, weight: .bold))
                .foregroundStyle(DriftStyle.words)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func words(_ text: String) -> some View {
        Text(text)
            .font(.driftRounded(.body))
            .foregroundStyle(DriftStyle.quietWords)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The support details as a file, written only when someone sends it.
struct SupportFile: Transferable, Sendable {
    let details: SupportDetails

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { try $0.details.canonicalJSONData() }
            .suggestedFileName("Drift-Remote-Details.json")
    }
}
