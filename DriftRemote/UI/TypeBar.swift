import SwiftUI
import UIKit

/// Typing on the other device: one line showing what was sent, over the phone's own keyboard. The trackpad stays
/// above it, because the search box over there has to be tapped first. It only adds and deletes at the end, so this
/// line and that one can't get out of step.
struct TypeBar: View {
    @ObservedObject var coordinator: RemoteCoordinator
    /// Where the keyboard starts, in the window; nil when it's away.
    @Binding var keyboardTop: CGFloat?
    /// How the remote makes room for the keyboard, and takes it back.
    static let motion = Animation.easeOut(duration: 0.25)

    var body: some View {
        let typing = coordinator.typing ?? .init()
        VStack(alignment: .leading, spacing: 8) {
            hint(typing)
                .font(.driftRounded(.subheadline, weight: .medium))
                .foregroundStyle(typing.refused == nil ? DriftStyle.quietWords : DriftStyle.trouble)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("type.hint")
            HStack(spacing: 10) {
                HStack(spacing: 2) {
                    Text(typing.line)
                        .font(.driftRounded(.title3, weight: .medium))
                        .foregroundStyle(DriftStyle.words)
                        .lineLimit(1)
                        .truncationMode(.head)
                    RoundedRectangle(cornerRadius: 1).fill(DriftStyle.moonlight).frame(width: 2, height: 24)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(DriftStyle.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(DriftStyle.moonlight.opacity(0.6), lineWidth: 1) }
                .accessibilityHidden(true)
                .overlay { KeyCatcher(coordinator: coordinator, line: typing.line, keyboardTop: $keyboardTop) }

                Button("Done", action: coordinator.endTyping)
                    // Quiet: the keyboard's own Search is the way to send.
                    .buttonStyle(.ouro(.outline, shape: .pill))
                    .accessibilityHint("Puts the keyboard away.")
                    .accessibilityIdentifier("type.done")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func hint(_ typing: RemoteCoordinator.Typing) -> Text {
        let target = coordinator.selectedTarget.label
        if let refused = typing.refused { return Text("“\(String(refused))” can’t be sent. Use plain letters, numbers and symbols.") }
        if typing.line.isEmpty { return Text("Tap the search box on the \(target) first.") }
        return Text("Your words go to the \(target). \(Image(systemName: "magnifyingglass")) searches.")
            .accessibilityLabel("Your words go to the \(target) as you type. Press Search to search and close this.")
    }
}

/// Takes keys straight from the keyboard with none of its help: no autocorrect, capitals, smart quotes or
/// predictions, which would change words already sent.
private struct KeyCatcher: UIViewRepresentable {
    let coordinator: RemoteCoordinator
    /// What was sent, for VoiceOver. Passed in so a new letter refreshes this view.
    let line: String
    @Binding var keyboardTop: CGFloat?

    func makeUIView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.type = { [weak coordinator] in coordinator?.type($0) }
        view.delete = { [weak coordinator] in coordinator?.deleteBackward() }
        let top = $keyboardTop
        view.keyboardMoved = { value in withAnimation(TypeBar.motion) { top.wrappedValue = value } }
        view.isAccessibilityElement = true
        view.accessibilityIdentifier = "type.line"
        view.accessibilityLabel = "Typing on your \(coordinator.selectedTarget.label)"
        return view
    }

    func updateUIView(_ view: CatcherView, context: Context) {
        view.accessibilityValue = line
    }

    static func dismantleUIView(_ view: CatcherView, coordinator: ()) { view.resignFirstResponder() }

    final class CatcherView: UIView, UIKeyInput {
        var type: (String) -> Void = { _ in }
        var delete: () -> Void = {}
        var keyboardMoved: (CGFloat?) -> Void = { _ in }

        override init(frame: CGRect) {
            super.init(frame: frame)
            addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(open)))
            NotificationCenter.default.addObserver(self, selector: #selector(keyboardChanges), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { DispatchQueue.main.async { [weak self] in self?.open() } }
        }

        @objc private func open() { becomeFirstResponder() }

        @objc private func keyboardChanges(_ note: Notification) {
            guard let window, let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let frame = window.convert(end, from: window.screen.coordinateSpace)
            // A floating or split keyboard doesn't reach the bottom, and nothing has to make way for it.
            let covers = frame.maxY >= window.bounds.maxY - 1 && frame.minY < window.bounds.maxY - 1
            keyboardMoved(covers ? frame.minY : nil)
        }

        override var canBecomeFirstResponder: Bool { true }

        // Delete always has something to do: the search box over there may not be empty.
        var hasText: Bool { true }
        func insertText(_ text: String) { type(text) }
        func deleteBackward() { delete() }

        var autocorrectionType: UITextAutocorrectionType { get { .no } set {} }
        var autocapitalizationType: UITextAutocapitalizationType { get { .none } set {} }
        var spellCheckingType: UITextSpellCheckingType { get { .no } set {} }
        var smartQuotesType: UITextSmartQuotesType { get { .no } set {} }
        var smartDashesType: UITextSmartDashesType { get { .no } set {} }
        var smartInsertDeleteType: UITextSmartInsertDeleteType { get { .no } set {} }
        var inlinePredictionType: UITextInlinePredictionType { get { .no } set {} }
        var keyboardType: UIKeyboardType { get { .asciiCapable } set {} }
        var keyboardAppearance: UIKeyboardAppearance { get { .dark } set {} }
        var returnKeyType: UIReturnKeyType { get { .search } set {} }
    }
}
