# Drift Remote

Drift Remote is a foreground-controlled iPhone and iPad remote that presents as a Bluetooth HID device to another Apple device. Version 1.0 is on the App Store, and version 1.1 adds layouts for iPhone Duo: open flat, half open on a table and folded shut. It has beta two-finger scrolling and local-only Diagnostics and Test Report tools, with no receiver app, account, network service, analytics, or tracking.

Keep Drift open and wake or unlock the other device; it may connect automatically. If it does not, choose Drift Remote in that device’s Settings › Bluetooth. Drift has no Apple Account integration and cannot observe why iOS made a connection.

Diagnostics are bounded and automatic; the Test Report contains only structured observations and optional context the user enters. Both stay on the controller unless the user deliberately opens the system share sheet. Drift does not identify the target or read its content.

This repository remains private while the hardware behavior and product direction are validated. The simulator tests do not prove over-the-air HID delivery, background-to-foreground recovery, HDMI behavior, or physical Drag, Scroll, Home, and playback compatibility. Those remain explicit device tests, not product-success claims.

Being on the App Store is not a claim of Bluetooth qualification. HOGP 1.2 requires Device Information with a legitimate PnP ID, and Drift has no assigned vendor identity. `docs/distribution-feasibility.md` records the open questions and Ari's decision to release.

## Releasing

Set the version and build in `project.yml`, the listing and What's New in `distribution/app-store/listing.json`, and merge. Then run the Release workflow on `main` (Actions, Release, Run workflow): it archives, uploads the build once and waits until App Store Connect has processed it.

## Development

- Xcode 26.6 or newer (27.1 or newer for the iPhone Duo layouts)
- iOS/iPadOS 26 deployment target
- Project files generated with XcodeGen

Run `make bootstrap` to generate the Xcode project, then `make test` for the unit suite.
