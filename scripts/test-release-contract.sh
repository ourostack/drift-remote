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
jq -e '.channels[0].testflight.build.whatsNew | startswith("This build is an exploratory")' "$manifest" >/dev/null
if rg -n 'Command-H' "$repo_root/DriftRemote" "$repo_root/README.md" "$repo_root/docs" "$repo_root/distribution"; then
  print -u2 "Legacy Command-H Home claim found"
  exit 1
fi
[[ "$(/usr/libexec/PlistBuddy -c 'Print :NSBluetoothAlwaysUsageDescription' "$info")" == "Drift uses Bluetooth to appear as a remote to another device you choose. It does not scan for or collect data from nearby devices." ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :NSPrivacyTracking' "$privacy")" == "false" ]]
grep -q 'NSPrivacyAccessedAPICategoryUserDefaults' "$privacy"
grep -q 'CA92.1' "$privacy"
grep -q 'The Drift app does not collect, store off-device, transmit, sell, or share personal data.' "$repo_root/PrivacySite/index.html"
if rg -n 'NSBluetoothPeripheralUsageDescription|AGPL|GNU AFFERO' "$repo_root/DriftRemote" "$repo_root/distribution"; then
  print -u2 "Forbidden release string found"
  exit 1
fi
