import SwiftUI

/// The six buttons, always in the same places so a thumb learns them. Play/Pause is the largest, in the middle of the
/// bottom row. Type sits above it, not Home: a thumb that slips onto Type does no harm, and one that slips onto Home
/// ends the film.
struct ControlPad: View {
    @ObservedObject var coordinator: RemoteCoordinator
    /// The room for both rows; nil takes the usual height.
    var rowHeights: (top: CGFloat, bottom: CGFloat)
    @Environment(\.dynamicTypeSize) private var typeSize

    static let gap: CGFloat = 10

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                // Two across, so the words keep their size.
                Grid(horizontalSpacing: Self.gap, verticalSpacing: Self.gap) {
                    GridRow { key(.back); key(.home) }
                    GridRow { type; key(.playPause) }
                    GridRow { key(.volumeDown); key(.volumeUp) }
                }
                .frame(height: rowHeights.bottom * 3 + Self.gap * 2)
            } else {
                GeometryReader { proxy in
                    let unit = (proxy.size.width - Self.gap * 2) / 3.3
                    VStack(spacing: Self.gap) {
                        row(unit, height: rowHeights.top) { key(.back) } middle: { type } trailing: { key(.home) }
                        row(unit, height: rowHeights.bottom) { key(.volumeDown) } middle: { key(.playPause) } trailing: { key(.volumeUp) }
                    }
                }
                .frame(height: rowHeights.top + rowHeights.bottom + Self.gap)
            }
        }
        // The buttons are symbols first; past this the words push them out.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private func row(_ unit: CGFloat, height: CGFloat, @ViewBuilder leading: () -> some View, @ViewBuilder middle: () -> some View, @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: Self.gap) {
            leading().frame(width: unit)
            middle().frame(width: unit * 1.3)
            trailing().frame(width: unit)
        }
        .frame(height: height)
    }

    @ViewBuilder private func key(_ key: RemoteKey) -> some View {
        if key.isOffered { RemoteKeyButton(key: key, coordinator: coordinator) } else { Color.clear }
    }

    private var type: some View {
        let ready = coordinator.session.availability(for: .type) == .available
        return Button(action: coordinator.beginTyping) {
            KeyFace(symbol: "keyboard", word: "Type", ready: ready)
        }
        .buttonStyle(KeyPress())
        .accessibilityLabel("Type")
        .accessibilityHint("Type on your \(coordinator.selectedTarget.label) with this keyboard.")
        .accessibilityValue(ready ? "" : "Not connected")
        .accessibilityIdentifier("remote.control.type")
    }
}

extension RemoteKey {
    var word: String {
        switch self {
        case .back: "Back"
        case .home: "Home"
        case .playPause: "Play/Pause"
        case .volumeDown: "Volume −"
        case .volumeUp: "Volume +"
        case .screenOff: "Turn off screen"
        case .showKeyboard: "Bring it back"
        }
    }

    var spoken: String {
        switch self {
        case .playPause: "Play or pause"
        case .volumeDown: "Volume down"
        case .volumeUp: "Volume up"
        default: word
        }
    }

    var symbol: String {
        switch self {
        case .back: "arrow.uturn.backward"
        case .home: "house.fill"
        case .playPause: "playpause.fill"
        case .volumeDown: "speaker.minus.fill"
        case .volumeUp: "speaker.plus.fill"
        case .screenOff: "moon.zzz"
        case .showKeyboard: "keyboard"
        }
    }
}

struct RemoteKeyButton: View {
    let key: RemoteKey
    @ObservedObject var coordinator: RemoteCoordinator
    /// Resets by itself however the touch ends, a cancelled one included, so the volume can't run on.
    @GestureState private var held = false

    private var availability: ActionAvailability { coordinator.session.availability(for: key.capability) }

    var body: some View {
        control
            .accessibilityLabel(key.spoken)
            .accessibilityValue(value)
            .accessibilityIdentifier("remote.control.\(key.rawValue)")
    }

    @ViewBuilder private var control: some View {
        let face = KeyFace(symbol: key.symbol, word: key.word, ready: availability == .available, main: key == .playPause)
        if key == .volumeUp || key == .volumeDown {
            face
                .modifier(KeyPressed(pressed: held))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).updating($held) { _, held, _ in held = true })
                .onChange(of: held) { _, down in down ? coordinator.beginVolume(key) : coordinator.endVolume() }
                .onDisappear { coordinator.endVolume() }
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction {
                    coordinator.beginVolume(key)
                    coordinator.endVolume()
                }
        } else {
            Button { coordinator.perform(.key(key)) } label: { face }
                .buttonStyle(KeyPress())
        }
    }

    private var value: String {
        switch availability {
        case .available: ""
        case .notConnected: "Not connected"
        case .unavailableDevice, .unavailableBoot: "Doesn’t work with this device"
        }
    }
}

/// A button's symbol over its word.
private struct KeyFace: View {
    let symbol: String
    let word: String
    let ready: Bool
    var main = false

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: main ? 27 : 21, weight: .semibold))
                .frame(height: 28)
            Text(word)
                .font(.driftRounded(.footnote, weight: .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .foregroundStyle(main ? DriftStyle.moonlight : DriftStyle.words)
        .opacity(ready ? 1 : 0.45)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(main && ready ? DriftStyle.moonlight.opacity(0.14) : DriftStyle.surface)
        .clipShape(RoundedRectangle(cornerRadius: DriftStyle.buttonCorner, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: DriftStyle.buttonCorner, style: .continuous)
                .stroke(main && ready ? DriftStyle.moonlight.opacity(0.5) : DriftStyle.edge, lineWidth: 1)
        }
    }
}

private struct KeyPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(KeyPressed(pressed: configuration.isPressed))
    }
}

private struct KeyPressed: ViewModifier {
    let pressed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay {
                RoundedRectangle(cornerRadius: DriftStyle.buttonCorner, style: .continuous)
                    .fill(DriftStyle.moonlight.opacity(pressed ? 0.22 : 0))
                    .allowsHitTesting(false)
            }
            .scaleEffect(pressed && !reduceMotion ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: pressed)
    }
}

/// The bottom line, under the thumb: who's connected, and the one menu.
struct RemoteFooter: View {
    @ObservedObject var coordinator: RemoteCoordinator
    /// The buttons stand beside the trackpad here, so which side they're on is worth asking.
    let canSwapSides: Bool
    let showHelp: () -> Void

    var body: some View {
        // Whole words when they fit on one line; beside a narrow trackpad, or under a longer notice, the menus shrink
        // to their symbols.
        ViewThatFits(in: .horizontal) {
            row(sleepWord: true, moreWord: true, wraps: false)
            row(sleepWord: true, moreWord: false, wraps: false)
            row(sleepWord: false, moreWord: false, wraps: true)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
    }

    private func row(sleepWord: Bool, moreWord: Bool, wraps: Bool) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(coordinator.session.isConnected ? DriftStyle.moonlight : DriftStyle.quietWords.opacity(0.5))
                .frame(width: 9, height: 9)
                .accessibilityHidden(true)
            Text(coordinator.notice?.words ?? status)
                .font(.driftRounded(.subheadline, weight: .medium))
                .foregroundStyle(coordinator.notice == nil ? DriftStyle.quietWords : DriftStyle.words)
                .fixedSize(horizontal: !wraps, vertical: true)
                .accessibilityIdentifier("remote.status")
            Spacer(minLength: 0)
            if coordinator.session.isConnected, RemoteKey.screenOff.isOffered {
                // A menu, not a button: a thumb that lands here in the dark mustn't lock the other device.
                Menu {
                    Button { coordinator.perform(.key(.screenOff)) } label: {
                        Text("Turn off \(coordinator.selectedTarget.label) screen")
                        Text("You’ll need its passcode to wake it.")
                        Image(systemName: RemoteKey.screenOff.symbol)
                    }
                } label: {
                    pill("Sleep", symbol: RemoteKey.screenOff.symbol, word: sleepWord)
                }
                .accessibilityIdentifier("remote.sleep")
            }
            Menu {
                if canSwapSides {
                    Button(coordinator.buttonsOnLeft ? "Move buttons to the right" : "Move buttons to the left", systemImage: "arrow.left.arrow.right") {
                        withAnimation { coordinator.buttonsOnLeft.toggle() }
                    }
                }
                Button("Help", systemImage: "questionmark.circle", action: showHelp)
            } label: {
                pill("More", symbol: "ellipsis", word: moreWord)
            }
            .menuOrder(.fixed)
            .accessibilityIdentifier("remote.more")
        }
    }

    private func pill(_ name: String, symbol: String, word: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
            if word { Text(name).fixedSize() }
        }
        .font(.driftRounded(.subheadline, weight: .semibold))
        .foregroundStyle(DriftStyle.words)
        .padding(.horizontal, word ? 14 : 0)
        .frame(minWidth: 44, minHeight: 44)
        .background(DriftStyle.surface, in: Capsule())
        .contentShape(Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
    }

    private var status: String { coordinator.session.isConnected ? "Connected" : "Not connected" }
}
