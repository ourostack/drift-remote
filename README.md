# Drift Remote

Drift Remote is a foreground-controlled iPhone and iPad remote that presents as a Bluetooth HID device to another Apple device. The version 1.0 build 3 candidate hardens connection epochs and foreground recovery, adds beta two-finger scrolling, and adds local-only Diagnostics and Test Report tools without adding a receiver app, account, network service, analytics, or tracking.

Keep Drift open and wake or unlock the other device; it may connect automatically. If it does not, choose Drift Remote in that device’s Settings › Bluetooth. Drift has no Apple Account integration and cannot observe why iOS made a connection.

Diagnostics are bounded and automatic; the Test Report contains only structured observations and optional context the user enters. Both stay on the controller unless the user deliberately opens the system share sheet. Drift does not identify the target or read its content.

This repository remains private while the hardware behavior and product direction are validated. The simulator tests do not prove over-the-air HID delivery, background-to-foreground recovery, HDMI behavior, or physical Drag, Scroll, Home, and playback compatibility. Those remain explicit build-3 device tests, not product-success claims.

The current candidate is not an App Store release or a claim of Bluetooth qualification. HOGP 1.2 requires Device Information with a legitimate PnP ID; Drift has neither an assigned vendor identity nor written Apple/SIG clearance for distribution beyond the current developer-only experiment.

## Development

- Xcode 26.6 or newer
- iOS/iPadOS 26 deployment target
- Project files generated with XcodeGen

Run `make bootstrap` to generate the Xcode project, then `make test` for the unit suite.
