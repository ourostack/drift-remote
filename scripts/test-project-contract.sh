#!/bin/zsh
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$repo_root"

[[ -f project.yml ]]
[[ -f DriftRemote/Resources/PrivacyInfo.xcprivacy ]]
[[ -f DriftRemote/Resources/Info.plist ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :NSBluetoothAlwaysUsageDescription' DriftRemote/Resources/Info.plist)" == "Drift uses Bluetooth to appear as a remote to another device you choose. It does not scan for or collect data from nearby devices." ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :UIBackgroundModes:0' DriftRemote/Resources/Info.plist)" == "bluetooth-peripheral" ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :ITSAppUsesNonExemptEncryption' DriftRemote/Resources/Info.plist)" == "false" ]]
if /usr/libexec/PlistBuddy -c 'Print :NSBluetoothPeripheralUsageDescription' DriftRemote/Resources/Info.plist >/dev/null 2>&1; then
  print -u2 "Legacy Bluetooth usage key must not exist"
  exit 1
fi
grep -q 'PRODUCT_BUNDLE_IDENTIFIER: app.driftremote' project.yml
grep -q 'TARGETED_DEVICE_FAMILY: "1,2"' project.yml
grep -q 'MARKETING_VERSION: "1.1.2"' project.yml
grep -q 'CURRENT_PROJECT_VERSION: "10"' project.yml
grep -q 'LM_SKIP_METADATA_EXTRACTION: true' project.yml
[[ "$(grep -c 'CURRENT_PROJECT_VERSION = 10;' DriftRemote.xcodeproj/project.pbxproj)" == "2" ]]
[[ "$(grep -c 'LM_SKIP_METADATA_EXTRACTION = YES;' DriftRemote.xcodeproj/project.pbxproj)" == "2" ]]
if rg -q 'CURRENT_PROJECT_VERSION = 2;' DriftRemote.xcodeproj/project.pbxproj; then
  print -u2 "Generated project still contains build 2"
  exit 1
fi
# iOS hands saved services back before Drift's own code runs, and a failure there crashes Drift each time it starts.
if grep -rn 'RestoreIdentifierKey' DriftRemote --include='*.swift'; then
  print -u2 "Don't ask iOS to save Bluetooth state: it can crash Drift in the background when handed back"
  exit 1
fi
grep -q 'DriftRemote iPhone:' project.yml
grep -q 'DriftRemote iPad:' project.yml
jq -e '.UIBackgroundModes == ["bluetooth-peripheral"]' <(/usr/bin/plutil -convert json -o - DriftRemote/Resources/Info.plist) >/dev/null
grep -Fq 'title: "Ready to connect"' DriftRemote/Model/RemoteSession.swift
grep -Fq 'Your other device may connect automatically.' DriftRemote/Model/RemoteSession.swift
grep -Fq 'Open Connection Help if you need the Bluetooth Settings fallback.' DriftRemote/Model/RemoteSession.swift
grep -Fq '.navigationTitle("Connection Help")' DriftRemote/UI/PairingHelpView.swift
grep -Fq '.navigationBarTitleDisplayMode(.inline)' DriftRemote/UI/PairingHelpView.swift
if rg -q 'font\(\.system\(size:' DriftRemote/UI/PairingHelpView.swift DriftRemote/UI/CompatibilityView.swift DriftRemote/UI/TestReportView.swift; then
  print -u2 "Help, compatibility, and report text must use Dynamic Type styles"
  exit 1
fi
grep -Fq 'Drift may connect automatically.' DriftRemote/UI/PairingHelpView.swift
grep -Fq 'If it doesn’t, open Settings › Bluetooth' DriftRemote/UI/PairingHelpView.swift
grep -Fq '.accessibilityLabel("Connection help")' DriftRemote/UI/RemoteView.swift
grep -Fq 'case .home: "Sends the standard Home command to the other device."' DriftRemote/UI/RemoteView.swift
grep -Fq 'StatusHeaderLayout.usesCompactInstructions(' DriftRemote/UI/RemoteView.swift
grep -Fq '"Tap • Hold to drag • Two fingers to scroll"' DriftRemote/UI/RemoteView.swift
grep -Fq '.navigationTitle("Test Report")' DriftRemote/UI/TestReportView.swift
grep -Fq '.navigationTitle("Diagnostics")' DriftRemote/UI/TestReportView.swift
grep -Fq '.accessibilityIdentifier("diagnostics.preview")' DriftRemote/UI/TestReportView.swift

screenshot_script="scripts/capture-screenshots.sh"
grep -Fq 'portrait_fixtures=(connected pairingHelp compatibilityMixed testReport diagnostics)' "$screenshot_script"
grep -Fq 'accessibility_fixtures=(pairingHelp compatibilityMixed testReport)' "$screenshot_script"
grep -Fq 'accessibility-extra-extra-extra-large' "$screenshot_script"
grep -Fq 'landscape-connected-standard.png' "$screenshot_script"
grep -Fq 'VisualSnapshotTests/testConnectedLandscapeSnapshot' "$screenshot_script"
grep -Fq 'settled_frame_attempts=12' "$screenshot_script"
grep -Fq 'settled_frame_interval=1' "$screenshot_script"
grep -Fq 'cmp -s "$first" "$second"' "$screenshot_script"
grep -Fq 'xcrun simctl uninstall "$id" "$bundle_id"' "$screenshot_script"
grep -Fq 'Expected 18 screenshots' "$screenshot_script"
