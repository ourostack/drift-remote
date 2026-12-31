import CoreTransferable
import OuroHX
import OuroIdeas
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
    /// Kept, so folding or turning a Duo doesn't close the page someone is writing on.
    @OuroKeptState private var ideasShown = false
    @Environment(\.scenePhase) private var scenePhase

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

    private var ideas: some View {
        IdeasRow(.drift) { ideasShown = true }
            .font(.driftRounded(.headline))
            .padding(.horizontal, 18)
            .padding(.vertical, 6)
            .background(DriftStyle.surface, in: .rect(cornerRadius: DriftStyle.buttonCorner, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: DriftStyle.buttonCorner, style: .continuous).strokeBorder(DriftStyle.edge) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            // Whoever opens Help before connecting is stuck on connecting.
            if coordinator.session.isConnected {
                ideas
                trackpad
                connect
            } else {
                connect
                ideas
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
                words("No account, no ads, no tracking. What you type goes to the \(target) and is never kept, except an idea you send us.")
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
        .task(id: scenePhase) { if scenePhase == .active, Ideas.driftMayHaveNews { await Ideas.drift.refresh() } }
        // It has a close button of its own, because only one on a book's page is given one.
        .ouroFoldSheet(isPresented: $ideasShown, surface: DriftStyle.night, closeLabel: nil) { IdeasSheet() }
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

/// The page behind "Got an idea?". Everything on it is Ouro UI's.
private struct IdeasSheet: View {
    @Environment(\.ouroFoldSheetClose) private var close

    var body: some View {
        NavigationStack {
            IdeasBoard(.drift)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Close", systemImage: "xmark") { close() }.keyboardShortcut(.cancelAction)
                    }
                }
        }
        .fontDesign(.rounded)
        .ouroTheme(DriftStyle.theme)
        .presentationDetents([.large])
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
