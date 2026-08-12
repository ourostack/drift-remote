#!/bin/zsh
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
iphone_id="${DRIFT_IPHONE_DESTINATION_ID:-4B8BA990-6629-4324-A2DA-83EA4D7C68F9}"
ipad_id="${DRIFT_IPAD_DESTINATION_ID:-7EA5F4D6-A529-4150-A751-C7C33105F931}"
output="$repo_root/artifacts/screenshots"
bundle_id="app.driftremote"

mkdir -p "$output"
xcodebuild build -quiet -project "$repo_root/DriftRemote.xcodeproj" -scheme "DriftRemote iPhone" -sdk iphonesimulator -destination "generic/platform=iOS Simulator" CODE_SIGNING_ALLOWED=NO
app_path="$(find "$HOME/Library/Developer/Xcode/DerivedData" -path '*/Build/Products/Debug-iphonesimulator/Drift Remote.app' -print -quit)"
[[ -d "$app_path" ]] || { print -u2 "Built simulator app not found"; exit 1; }

fixtures=(permissionPrimer readyToPair connected disconnected pairingHelp hidServiceRejected compatibilityMixed connectedMouseOnly connectedBoot)
for entry in "iphone:$iphone_id" "ipad:$ipad_id"; do
  device="${entry%%:*}"
  id="${entry#*:}"
  xcrun simctl boot "$id" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$id" -b
  xcrun simctl install "$id" "$app_path"
  xcrun simctl status_bar "$id" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 || true
  for fixture in "${fixtures[@]}"; do
    xcrun simctl terminate "$id" "$bundle_id" >/dev/null 2>&1 || true
    xcrun simctl launch "$id" "$bundle_id" -drift-fixture "$fixture" -AppleLanguages '(en)' -AppleLocale en_US >/dev/null
    sleep 1
    xcrun simctl io "$id" screenshot "$output/$device-portrait-$fixture-standard.png" >/dev/null
  done
done
