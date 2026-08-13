# Drift Remote

Drift Remote is an exploratory iPhone and iPad remote that presents as a Bluetooth HID device to another Apple device. Build 2 validates pointer movement, tap-to-click, hold-to-drag, Back, Home, and Play/Pause with an HDMI-connected iPhone or iPad.

Keep Drift open and wake or unlock the other device; it may connect automatically. If it does not, choose Drift Remote in that device’s Settings › Bluetooth. Drift has no Apple Account integration and cannot observe why iOS made a connection.

This repository is private while the hardware behavior and product direction are being validated. The current build is not an App Store release or a claim of Bluetooth qualification.

## Development

- Xcode 26.6 or newer
- iOS/iPadOS 26 deployment target
- Project files generated with XcodeGen

Run `make bootstrap` to generate the Xcode project, then `make test` for the unit suite.
