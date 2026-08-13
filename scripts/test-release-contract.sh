#!/bin/zsh
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
manifest="$repo_root/distribution/apple-distribution.json"
info="$repo_root/DriftRemote/Resources/Info.plist"
privacy="$repo_root/DriftRemote/Resources/PrivacyInfo.xcprivacy"

jq -e '.app.name == "Drift Remote" and .app.bundleId == "app.driftremote" and .app.sku == "drift-remote-ios"' "$manifest" >/dev/null
jq -e '.team.teamId == "743GT2AJ24" and .team.providerPublicId == "9735080289"' "$manifest" >/dev/null
jq -e '.channels[0].testflight.groups == [{"name":"Drift Remote Internal","type":"internal","feedbackEnabled":true}]' "$manifest" >/dev/null
jq -e '.channels[0].testflight.build.autoNotifyEnabled == true and .channels[0].testflight.build.notifyTesters == false' "$manifest" >/dev/null
jq -e '.channels[0].testflight.build.whatsNew | contains("Build 2") and contains("hold-to-drag") and contains("Consumer AC Home") and contains("connect automatically") and contains("Settings › Bluetooth")' "$manifest" >/dev/null
jq -e '.channels[0].testflight.betaApp.description | contains("connect automatically") and contains("Settings › Bluetooth") and contains("no receiver app or Wi-Fi")' "$manifest" >/dev/null
if rg -n 'Command-H' "$repo_root/DriftRemote" "$repo_root/README.md" "$repo_root/docs" "$repo_root/distribution"; then
  print -u2 "Legacy Command-H Home claim found"
  exit 1
fi
[[ "$(/usr/libexec/PlistBuddy -c 'Print :NSBluetoothAlwaysUsageDescription' "$info")" == "Drift uses Bluetooth to appear as a remote to another device you choose. It does not scan for or collect data from nearby devices." ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :NSPrivacyTracking' "$privacy")" == "false" ]]
grep -q 'NSPrivacyAccessedAPICategoryUserDefaults' "$privacy"
grep -q 'CA92.1' "$privacy"
grep -q 'The Drift app does not collect, store off-device, transmit, sell, or share personal data.' "$repo_root/PrivacySite/index.html"
grep -Fq 'may connect automatically' "$repo_root/README.md"
grep -Fq 'does not receive an Apple Account identifier' "$repo_root/docs/architecture.md"
grep -Fq 'iOS does not tell Drift why a target connected' "$repo_root/docs/testing.md"
grep -Fq 'If it does not connect, open Settings › Bluetooth' "$repo_root/docs/testing.md"
grep -Fq 'source_build_number=' "$repo_root/scripts/archive.sh"
grep -Fq 'DRIFT_TESTFLIGHT_BUILD_NUMBER:-$source_build_number' "$repo_root/scripts/archive.sh"
grep -Fq 'ApplicationProperties:CFBundleVersion' "$repo_root/scripts/archive.sh"
if rg -n 'DRIFT_TESTFLIGHT_BUILD_NUMBER:-1|same Apple (ID|Account).*(connect|pair)|because.*Apple Account' "$repo_root/scripts/archive.sh" "$repo_root/DriftRemote" "$repo_root/README.md" "$repo_root/docs" "$repo_root/distribution"; then
  print -u2 "Hard-coded build default or conclusive Apple Account claim found"
  exit 1
fi
if rg -n 'NSBluetoothPeripheralUsageDescription|AGPL|GNU AFFERO' "$repo_root/DriftRemote" "$repo_root/distribution"; then
  print -u2 "Forbidden release string found"
  exit 1
fi
