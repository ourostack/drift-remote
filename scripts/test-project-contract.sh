#!/bin/zsh
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_root"

[[ -f project.yml ]]
[[ -f DriftRemote/Resources/PrivacyInfo.xcprivacy ]]
[[ -f DriftRemote/Resources/Info.plist ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :NSBluetoothAlwaysUsageDescription' DriftRemote/Resources/Info.plist)" == "Drift uses Bluetooth to appear as a remote to another device you choose. It does not scan for or collect data from nearby devices." ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :UIBackgroundModes:0' DriftRemote/Resources/Info.plist)" == "bluetooth-peripheral" ]]
if /usr/libexec/PlistBuddy -c 'Print :NSBluetoothPeripheralUsageDescription' DriftRemote/Resources/Info.plist >/dev/null 2>&1; then
  print -u2 "Legacy Bluetooth usage key must not exist"
  exit 1
fi
grep -q 'PRODUCT_BUNDLE_IDENTIFIER: app.driftremote' project.yml
grep -q 'TARGETED_DEVICE_FAMILY: "1,2"' project.yml
grep -q 'CURRENT_PROJECT_VERSION: "2"' project.yml
grep -q 'DriftRemote iPhone:' project.yml
grep -q 'DriftRemote iPad:' project.yml
grep -Fq 'title: "Ready to connect"' DriftRemote/Model/RemoteSession.swift
grep -Fq 'Your other device may connect automatically.' DriftRemote/Model/RemoteSession.swift
grep -Fq 'Open Connection Help if you need the Bluetooth Settings fallback.' DriftRemote/Model/RemoteSession.swift
grep -Fq '.navigationTitle("Connect another device")' DriftRemote/UI/PairingHelpView.swift
grep -Fq 'Drift may connect automatically.' DriftRemote/UI/PairingHelpView.swift
grep -Fq 'If it doesn’t, open Settings › Bluetooth' DriftRemote/UI/PairingHelpView.swift
grep -Fq '.accessibilityLabel("Connection help")' DriftRemote/UI/RemoteView.swift
grep -Fq 'case .home: "Sends the standard Home command to the other device."' DriftRemote/UI/RemoteView.swift

screenshot_script="scripts/capture-screenshots.sh"
grep -Fq 'portrait_fixtures=(readyToPair connected disconnected pairingHelp compatibilityMixed connectedMouseKeyboard connectedMouseConsumer connectedBoot)' "$screenshot_script"
grep -Fq 'accessibility_fixtures=(pairingHelp compatibilityMixed)' "$screenshot_script"
grep -Fq 'accessibility-extra-extra-extra-large' "$screenshot_script"
grep -Fq 'landscape-connected-standard.png' "$screenshot_script"
