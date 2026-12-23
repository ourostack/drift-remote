import SwiftUI
import UIKit

/// The open iPhone Duo's panes (`FoldRemoteArrangement`). A pane already ends 24 points short of the fold's centre
/// line; this padding keeps everything a further 20 points from it, and from the screen's edges.
enum FoldRemoteMetrics {
    static let panePadding: CGFloat = 20
}

/// What each touch on the trackpad does, in the words the status line and VoiceOver's hint already use.
enum GestureLegend {
    struct Row: Equatable {
        let symbol: String
        let text: String
    }

    static let rows = [
        Row(symbol: "hand.point.up.left", text: "Glide to move"),
        Row(symbol: "hand.tap", text: "Tap to click"),
        Row(symbol: "hand.draw", text: "Hold to drag"),
        Row(symbol: "arrow.up.and.down", text: "Two fingers to scroll"),
    ]
}

/// The status with a pane to itself: the connection in large type and, once connected, what each touch does, one to
/// a line. The upper half of the open iPhone Duo held tall, which stands facing you when the Duo is half open on a
/// table, and the top of the leading page when it is open wide.
struct StatusPane: View {
    let session: RemoteSession
    /// Centred down the pane (the standing half, read from a little way off) or at its top (a page).
    let centred: Bool
    let helpEmphasized: Bool
    let helpAction: () -> Void

    var body: some View {
        // The legend goes first when the pane is too short for it, at the largest text sizes: the line under the
        // title says the same in one sentence. Past that, the pane scrolls rather than cut a word.
        ViewThatFits(in: .vertical) {
            content(legend: true)
            content(legend: false)
            ScrollView { content(legend: false) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: centred ? .leading : .topLeading)
        .overlay(alignment: .topTrailing) {
            RemoteHelpButton(large: false, emphasized: helpEmphasized, action: helpAction)
        }
    }

    private func content(legend: Bool) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center, spacing: 14) {
                Circle()
                    .fill(session.statusColor)
                    .frame(width: 12, height: 12)
                    .overlay(Circle().stroke(session.statusColor.opacity(0.2), lineWidth: 9))
                    .padding(.leading, 6)
                    .accessibilityHidden(true)
                Text(session.title)
                    .font(.driftRounded(.title, weight: .semibold))
                    .foregroundStyle(DriftStyle.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("remote.status.title")
                    .accessibilityAddTraits(.isHeader)
            }
            // Room for the help button, which sits over the pane's top trailing corner.
            .padding(.trailing, 56)

            if session.isConnected, legend {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(GestureLegend.rows, id: \.text) { row in
                        HStack(alignment: .firstTextBaseline, spacing: 14) {
                            Image(systemName: row.symbol)
                                .foregroundStyle(DriftStyle.accent)
                                .frame(width: 30)
                                .accessibilityHidden(true)
                            Text(row.text)
                                .foregroundStyle(DriftStyle.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.driftRounded(.title3))
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("remote.legend")
            } else {
                Text(session.detail)
                    .font(.driftRounded(.title3))
                    .foregroundStyle(DriftStyle.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("remote.status.detail")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The leading page of the iPhone Duo open wide: the status at the top and the three buttons at the bottom, under the
/// thumb, each with its name. The trackpad has the trailing page.
struct BookControlsPage: View {
    @ObservedObject var coordinator: RemoteCoordinator
    let helpAction: () -> Void

    private struct Control: Identifiable {
        let symbol: String
        let action: RemoteAction
        let name: String
        var id: String { name }
    }

    private static let controls = [
        Control(symbol: "arrow.uturn.backward", action: .back, name: "Back"),
        Control(symbol: "circle.grid.2x2.fill", action: .home, name: "Home"),
        Control(symbol: "playpause.fill", action: .playPause, name: "Play/Pause"),
    ]

    var body: some View {
        VStack(spacing: 16) {
            StatusPane(
                session: coordinator.session,
                centred: false,
                helpEmphasized: coordinator.session.kind == .lookingLonger,
                helpAction: helpAction
            )
            // Side by side with the names under them; at the largest text sizes, where three names no longer fit
            // across the page, one to a line with its name beside it.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(Self.controls) { control in
                        VStack(spacing: 10) {
                            button(control)
                            name(control)
                        }
                        .frame(minWidth: 96)
                        .frame(maxWidth: .infinity)
                    }
                }
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Self.controls) { control in
                        HStack(spacing: 16) {
                            button(control)
                            name(control)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .shadow(color: .black.opacity(0.28), radius: 24, y: 12)
        }
        .padding(FoldRemoteMetrics.panePadding)
    }

    private func button(_ control: Control) -> some View {
        RemoteControlButton(symbol: control.symbol, action: control.action, layout: .bookPage, coordinator: coordinator)
    }

    /// The button says its own name to VoiceOver, so the printed one is for the eye only.
    private func name(_ control: Control) -> some View {
        Text(control.name)
            .font(.driftRounded(.subheadline, weight: .medium))
            .foregroundStyle(DriftStyle.textSecondary)
            .lineLimit(1)
            .fixedSize()
            .accessibilityHidden(true)
    }
}

/// The lower half of the iPhone Duo open tall: the trackpad with the buttons under it, the half that lies flat when
/// the Duo stands half open on a table. The status has the upper half.
struct TabletopControls: View {
    @ObservedObject var coordinator: RemoteCoordinator
    let size: CGSize

    var body: some View {
        let layout = RemoteLayout(size: size, idiom: .phone, fills: true)
        VStack(spacing: 12) {
            TrackpadView(coordinator: coordinator)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            ControlRow(coordinator: coordinator, layout: layout)
        }
        .padding(FoldRemoteMetrics.panePadding)
        .shadow(color: .black.opacity(0.28), radius: 24, y: 12)
    }
}
