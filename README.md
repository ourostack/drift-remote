# Drift Remote

Drift Remote is an exploratory iPhone and iPad remote that presents as a Bluetooth HID device to another Apple device. Its first private TestFlight validates pointer, click, keyboard-shortcut, and play/pause behavior with an HDMI-connected iPhone or iPad.

This repository is private while the hardware behavior and product direction are being validated. The current build is not an App Store release or a claim of Bluetooth qualification.

## Development

- Xcode 26.6 or newer
- iOS/iPadOS 26 deployment target
- Project files generated with XcodeGen

Run `make bootstrap` to generate the Xcode project, then `make test` for the unit suite.
