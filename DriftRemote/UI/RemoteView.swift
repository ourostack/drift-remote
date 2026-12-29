import OuroHX
import SwiftUI
import UIKit

struct RemoteView: View {
    @ObservedObject var coordinator: RemoteCoordinator
    @State private var helpShown = false
    @State private var keyboardTop: CGFloat?

    var body: some View {
        ZStack {
            DriftStyle.dusk
            OuroFoldReader(rules: RemoteLayout.foldRules) { posture, _ in
                GeometryReader { proxy in
                    // Nothing once typing ends, though the keyboard is still leaving, or the buttons come back over the trackpad.
                    let covered = coordinator.typing == nil ? 0 : keyboardTop.map { max(0, proxy.frame(in: .global).maxY - $0) } ?? 0
                    ZStack(alignment: .topLeading) {
                        if coordinator.session.showsRemote {
                            remote(posture, size: proxy.size, covered: covered)
                        } else {
                            setup(posture, size: proxy.size)
                        }
                        #if DEBUG
                        // Where the fold is, for the Duo tour: nothing to touch may enter this band.
                        if let fold = (posture.book ?? posture.tabletop)?.fold {
                            Color.clear
                                .frame(width: fold.width, height: fold.height)
                                .accessibilityElement()
                                .accessibilityIdentifier("ouro.fold")
                                .accessibilityLabel("Fold")
                                .position(x: fold.midX, y: fold.midY)
                                .allowsHitTesting(false)
                        }
                        #endif
                    }
                }
            }
            // The Type bar makes its own room, so the trackpad and the fold keep theirs.
            .ignoresSafeArea(.keyboard)
            .accessibilityHidden(coordinator.isDark)

            if coordinator.isDark { NightCover(coordinator: coordinator) }
        }
        .background(TouchWatcher { coordinator.touched() })
        .overlay(alignment: .topLeading) {
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityIdentifier("remote.root")
                .accessibilityValue(coordinator.session.fixtureName)
        }
        .onChange(of: coordinator.typing == nil) { _, ended in if ended { keyboardTop = nil } }
        .onChange(of: helpShown) { _, shown in coordinator.helpShown = shown }
        .onAppear {
            coordinator.viewAppeared()
            helpShown = coordinator.opensHelpInitially
        }
        .onDisappear { coordinator.viewDisappeared() }
        .ouroTheme(DriftStyle.theme)
    }

    private func showHelp() { helpShown = true }

    // MARK: The remote

    @ViewBuilder
    private func remote(_ posture: OuroFoldPosture, size: CGSize, covered: CGFloat) -> some View {
        switch posture {
        case let .book(split):
            // A page each; the keyboard covers the foot of both.
            let left = coordinator.buttonsOnLeft
            pane(shortened(left ? split.first : split.second, by: covered)) {
                buttonsPage.padding(20)
            }
            pane(shortened(left ? split.second : split.first, by: covered)) {
                TrackpadView(coordinator: coordinator, showSteps: showHelp, gesturesElsewhere: true).padding(20)
            }
            .animation(TypeBar.motion, value: coordinator.typing == nil)
        case let .tabletop(split):
            if coordinator.typing != nil {
                // The keyboard gets the half that lies flat, so typing and the trackpad go to the half that stands.
                // Decided by typing, not by the keyboard: moving the line once the keyboard is up would drop both.
                pane(split.first) { oneRemote(split.first.size, covered: 0) }
            } else {
                pane(split.first) {
                    VStack(spacing: 28) {
                        Moon(lit: coordinator.session.isConnected, size: 96)
                        GestureList(centred: true)
                    }
                    .padding(20)
                }
                pane(split.second) { oneRemote(split.second.size, covered: 0, gesturesElsewhere: true) }
            }
        default:
            oneRemote(size, covered: covered).frame(width: size.width, height: size.height)
        }
    }

    private func oneRemote(_ size: CGSize, covered: CGFloat, gesturesElsewhere: Bool = false) -> some View {
        OneRemote(coordinator: coordinator, size: CGSize(width: size.width, height: size.height - covered), keyboardTop: $keyboardTop, showHelp: showHelp, gesturesElsewhere: gesturesElsewhere)
            .padding(.bottom, covered)
            .modifier(HelpSheet(shown: $helpShown, coordinator: coordinator))
    }

    /// The open Duo's page of buttons, with what each touch does above them.
    private var buttonsPage: some View {
        VStack(spacing: 14) {
            if coordinator.typing == nil {
                ViewThatFits(in: .vertical) {
                    GestureList().frame(maxWidth: .infinity, alignment: .leading)
                    Color.clear.frame(height: 0)
                }
                .frame(maxHeight: .infinity, alignment: .top)
                ControlPad(coordinator: coordinator, rowHeights: (88, 100))
                RemoteFooter(coordinator: coordinator, canSwapSides: true, showHelp: showHelp)
            } else {
                Spacer(minLength: 0)
                TypeBar(coordinator: coordinator, keyboardTop: $keyboardTop)
            }
        }
        .modifier(HelpSheet(shown: $helpShown, coordinator: coordinator))
    }

    // MARK: Before the first connection

    @ViewBuilder
    private func setup(_ posture: OuroFoldPosture, size: CGSize) -> some View {
        let page = SetupPage(coordinator: coordinator, showHelp: showHelp)
            .modifier(HelpSheet(shown: $helpShown, coordinator: coordinator))
        if let split = posture.book ?? posture.tabletop {
            pane(split.first) { Moon(lit: coordinator.session.kind == .permissionPrimer || coordinator.session.kind == .readyToPair, size: 160) }
            pane(split.second) { page }
        } else {
            page.frame(width: size.width, height: size.height)
        }
    }

    private func pane(_ frame: CGRect, @ViewBuilder content: () -> some View) -> some View {
        content()
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
    }

    private func shortened(_ frame: CGRect, by covered: CGFloat) -> CGRect {
        CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: max(0, frame.height - covered))
    }
}

/// The whole remote in one piece: trackpad, buttons, and who's connected.
struct OneRemote: View {
    @ObservedObject var coordinator: RemoteCoordinator
    let size: CGSize
    @Binding var keyboardTop: CGFloat?
    let showHelp: () -> Void
    let gesturesElsewhere: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = RemoteLayout(size: size, typing: coordinator.typing != nil)
        // One layout value either way keeps the trackpad, and any touch on it, through a turn of the phone.
        let arrangement = layout.beside ? AnyLayout(HStackLayout(spacing: 16)) : AnyLayout(VStackLayout(spacing: 12))
        arrangement {
            if layout.showsTrackpad {
                TrackpadView(coordinator: coordinator, showSteps: showHelp, gesturesElsewhere: gesturesElsewhere)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .layoutPriority(typeSize.isAccessibilitySize ? 0 : 1)
                    .environment(\.layoutDirection, .leftToRight)
            } else {
                Spacer(minLength: 0)
            }
            VStack(spacing: 10) {
                if coordinator.typing != nil {
                    TypeBar(coordinator: coordinator, keyboardTop: $keyboardTop).transition(.identity)
                } else {
                    Group {
                        if layout.beside { Spacer(minLength: 0) }
                        ControlPad(coordinator: coordinator, rowHeights: (layout.topRow, layout.bottomRow))
                        RemoteFooter(coordinator: coordinator, canSwapSides: layout.beside, showHelp: showHelp)
                    }
                    .transition(.identity)
                }
            }
            .frame(width: layout.beside ? layout.panelWidth : nil)
            .environment(\.layoutDirection, .leftToRight)
        }
        // Mirrored, not reordered, so the trackpad keeps its place in the view and its touches.
        .environment(\.layoutDirection, layout.beside && coordinator.buttonsOnLeft ? .rightToLeft : .leftToRight)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .frame(maxWidth: layout.maxWidth, maxHeight: .infinity)
        // With the keyboard's own move, or the trackpad jumps to its new size before the keyboard has got there.
        .animation(TypeBar.motion, value: coordinator.typing == nil)
        .frame(maxWidth: .infinity)
    }
}

/// Nearly black, so the phone doesn't light the room. The next touch lands here, so it wakes the phone and does
/// nothing else.
private struct NightCover: View {
    @ObservedObject var coordinator: RemoteCoordinator

    var body: some View {
        Color.black
            .overlay {
                VStack(spacing: 16) {
                    Circle().fill(DriftStyle.moonlight.opacity(0.22)).frame(width: 44, height: 44)
                    Text("Touch to show the remote")
                        .font(.driftRounded(.subheadline, weight: .medium))
                        .foregroundStyle(DriftStyle.quietWords.opacity(0.45))
                }
            }
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onEnded { _ in
                coordinator.touched()
                #if DEBUG
                coordinator.wakeFixture()
                #endif
            })
            .transition(.opacity.animation(.easeInOut(duration: 0.6)))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Drift is dark. Touch to show the remote.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { coordinator.touched() }
            .accessibilityIdentifier("night.cover")
    }
}
