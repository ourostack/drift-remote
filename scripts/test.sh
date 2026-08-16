#!/bin/zsh
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
iphone_id="${DRIFT_IPHONE_DESTINATION_ID:-4B8BA990-6629-4324-A2DA-83EA4D7C68F9}"
ipad_id="${DRIFT_IPAD_DESTINATION_ID:-7EA5F4D6-A529-4150-A751-C7C33105F931}"
result_root="$repo_root/TestResults"

mkdir -p "$result_root"
rm -rf "$result_root/unit-iphone.xcresult" "$result_root/unit-ipad.xcresult"
"$repo_root/scripts/test-project-contract.sh"
"$repo_root/scripts/test-release-contract.sh"
"$repo_root/scripts/test-icon-contract.sh"
"$repo_root/scripts/test-coverage-scope-contract.sh"
ruby "$repo_root/scripts/test-coverage-policy.rb"

for id in "$iphone_id" "$ipad_id"; do
  xcrun simctl boot "$id" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$id" -b
done

xcodebuild test -quiet \
  -project "$repo_root/DriftRemote.xcodeproj" \
  -scheme "DriftRemote iPhone" \
  -destination "platform=iOS Simulator,id=$iphone_id" \
  -only-testing:DriftRemoteTests \
  -resultBundlePath "$result_root/unit-iphone.xcresult" \
  CODE_SIGNING_ALLOWED=NO

xcodebuild test -quiet \
  -project "$repo_root/DriftRemote.xcodeproj" \
  -scheme "DriftRemote iPad" \
  -destination "platform=iOS Simulator,id=$ipad_id" \
  -only-testing:DriftRemoteTests \
  -resultBundlePath "$result_root/unit-ipad.xcresult" \
  CODE_SIGNING_ALLOWED=NO

xcrun simctl list devices --json | jq --arg iphone "$iphone_id" --arg ipad "$ipad_id" '{resolved: [.devices[][] | select(.udid == $iphone or .udid == $ipad) | {name, udid, state}]}' > "$result_root/destinations.json"
