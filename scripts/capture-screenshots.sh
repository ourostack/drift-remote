#!/bin/zsh
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
iphone_id="${DRIFT_IPHONE_DESTINATION_ID:-4B8BA990-6629-4324-A2DA-83EA4D7C68F9}"
ipad_id="${DRIFT_IPAD_DESTINATION_ID:-7EA5F4D6-A529-4150-A751-C7C33105F931}"
output="$repo_root/artifacts/screenshots"
scratch="$repo_root/build/screenshots"
derived_data="$scratch/DerivedData"
bundle_id="app.driftremote"
portrait_fixtures=(connected pairingHelp compatibilityMixed testReport diagnostics)
accessibility_fixtures=(pairingHelp compatibilityMixed testReport)
settled_frame_attempts=12
settled_frame_interval=1
presentation_window=4

rm -rf "$output" "$scratch"
mkdir -p "$output" "$scratch"

xcodebuild build -quiet \
  -project "$repo_root/DriftRemote.xcodeproj" \
  -scheme "DriftRemote iPhone" \
  -sdk iphonesimulator \
  -destination "generic/platform=iOS Simulator" \
  -derivedDataPath "$derived_data" \
  CODE_SIGNING_ALLOWED=NO
app_path="$derived_data/Build/Products/Debug-iphonesimulator/Drift Remote.app"
[[ -d "$app_path" ]] || { print -u2 "Built simulator app not found"; exit 1; }

capture_fixture() {
  local id="$1"
  local fixture="$2"
  local destination="$3"
  local stem="${destination:t:r}"
  local first="$scratch/$stem-settle-a.png"
  local second="$scratch/$stem-settle-b.png"
  local attempt

  xcrun simctl terminate "$id" "$bundle_id" >/dev/null 2>&1 || true
  xcrun simctl launch "$id" "$bundle_id" -drift-fixture "$fixture" -AppleLanguages '(en)' -AppleLocale en_US >/dev/null
  sleep "$presentation_window"

  for attempt in {1..$settled_frame_attempts}; do
    xcrun simctl io "$id" screenshot "$first" >/dev/null
    sleep "$settled_frame_interval"
    xcrun simctl io "$id" screenshot "$second" >/dev/null
    if cmp -s "$first" "$second"; then
      cp "$second" "$destination"
      return 0
    fi
  done

  print -u2 "Fixture $fixture did not reach a byte-identical settled frame after $settled_frame_attempts attempts"
  return 1
}

capture_landscape() {
  local device="$1"
  local id="$2"
  local scheme="$3"
  local result="$scratch/$device-landscape.xcresult"
  local attachments="$scratch/$device-landscape-attachments"

  xcodebuild test -quiet \
    -project "$repo_root/DriftRemote.xcodeproj" \
    -scheme "$scheme" \
    -destination "platform=iOS Simulator,id=$id" \
    -derivedDataPath "$derived_data" \
    -only-testing:DriftRemoteTests/VisualSnapshotTests/testConnectedLandscapeSnapshot \
    -resultBundlePath "$result" \
    CODE_SIGNING_ALLOWED=NO
  xcrun xcresulttool export attachments --path "$result" --output-path "$attachments" >/dev/null

  local exported
  exported="$(jq -r '[.[] | .attachments[] | select(.suggestedHumanReadableName | startswith("landscape-connected")) | .exportedFileName][0] // empty' "$attachments/manifest.json")"
  [[ -n "$exported" && -f "$attachments/$exported" ]] || { print -u2 "Landscape screenshot attachment missing for $device"; exit 1; }
  cp "$attachments/$exported" "$output/$device-landscape-connected-standard.png"
}

for entry in "iphone:$iphone_id:DriftRemote iPhone" "ipad:$ipad_id:DriftRemote iPad"; do
  device="${entry%%:*}"
  remainder="${entry#*:}"
  id="${remainder%%:*}"
  scheme="${remainder#*:}"

  xcrun simctl boot "$id" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$id" -b
  xcrun simctl uninstall "$id" "$bundle_id" >/dev/null 2>&1 || true
  xcrun simctl install "$id" "$app_path"
  xcrun simctl ui "$id" appearance dark
  xcrun simctl ui "$id" content_size large
  xcrun simctl status_bar "$id" override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 || true

  for fixture in "${portrait_fixtures[@]}"; do
    capture_fixture "$id" "$fixture" "$output/$device-portrait-$fixture-standard.png"
  done

  xcrun simctl ui "$id" content_size accessibility-extra-extra-extra-large
  for fixture in "${accessibility_fixtures[@]}"; do
    capture_fixture "$id" "$fixture" "$output/$device-portrait-$fixture-accessibility-xxxl.png"
  done
  xcrun simctl ui "$id" content_size large

  capture_landscape "$device" "$id" "$scheme"
done

image_count="$(find "$output" -type f -name '*.png' | wc -l | tr -d ' ')"
[[ "$image_count" == "18" ]] || { print -u2 "Expected 18 screenshots, found $image_count"; exit 1; }
print "Captured 18 settled screenshots in $output"
