#!/bin/zsh
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
archive_path="$repo_root/build/apple/DriftRemote.xcarchive"
export_path="$repo_root/build/apple/testflight"
source_build_number="$(
  awk '$1 == "CURRENT_PROJECT_VERSION:" { gsub(/"/, "", $2); print $2; exit }' "$repo_root/project.yml"
)"
build_number="${DRIFT_TESTFLIGHT_BUILD_NUMBER:-$source_build_number}"
source_version="$(
  awk '$1 == "MARKETING_VERSION:" { gsub(/"/, "", $2); print $2; exit }' "$repo_root/project.yml"
)"
config_path="${APPLE_DISTRIBUTION_KIT_CONFIG:-$HOME/Library/Application Support/AppleDistributionKit/app-store-connect/config.json}"
key_id=""
issuer_id=""
key_path=""

[[ "$source_build_number" =~ ^[0-9]+$ ]] || { print -u2 "Committed CURRENT_PROJECT_VERSION must be numeric"; exit 1; }
[[ "$source_version" =~ ^[0-9]+(\.[0-9]+)+$ ]] || { print -u2 "Committed MARKETING_VERSION must look like 1.1"; exit 1; }
[[ "$build_number" =~ ^[0-9]+$ ]] || { print -u2 "DRIFT_TESTFLIGHT_BUILD_NUMBER must be numeric"; exit 1; }

auth_args=()
if [[ -f "$config_path" ]]; then
  key_id="$(jq -r '.keyId // empty' "$config_path")"
  issuer_id="$(jq -r '.issuerId // empty' "$config_path")"
  key_path="$(jq -r '.privateKeyPath // empty' "$config_path")"
  if [[ -n "$key_id" && -n "$issuer_id" && -f "$key_path" ]]; then
    auth_args=(-authenticationKeyPath "$key_path" -authenticationKeyID "$key_id" -authenticationKeyIssuerID "$issuer_id")
  fi
fi

redact_xcodebuild_output() {
  local line
  local saw_warning=0
  while IFS= read -r line; do
    [[ "${(L)line}" == *"warning:"* ]] && saw_warning=1
    [[ -n "$key_path" ]] && line="${line//$key_path/<redacted-key-path>}"
    [[ -n "$key_id" ]] && line="${line//$key_id/<redacted-key-id>}"
    [[ -n "$issuer_id" ]] && line="${line//$issuer_id/<redacted-issuer-id>}"
    print -r -- "$line"
  done
  (( saw_warning == 0 ))
}

rm -rf "$archive_path" "$export_path"
mkdir -p "$(dirname "$archive_path")" "$export_path"

# The archive is not signed. Signing it here makes Xcode create a development certificate on an empty runner, and
# revoking that one emails the account holder. The export below signs the app with Apple's cloud-managed distribution
# certificate, so nothing is created. An unsigned archive carries no entitlements, so Drift must have none.
entitlements="$(plutil -convert json -o - "$repo_root/DriftRemote/Resources/DriftRemote.entitlements")"
[[ "$entitlements" == "{}" ]] || { print -u2 "Drift has entitlements now, and an unsigned archive drops them. Sign the archive with a kept certificate."; exit 1; }

xcodebuild \
  -project "$repo_root/DriftRemote.xcodeproj" \
  -scheme "DriftRemote iPhone" \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath "$archive_path" \
  archive CODE_SIGNING_ALLOWED=NO \
  DEVELOPMENT_TEAM=743GT2AJ24 CURRENT_PROJECT_VERSION="$build_number" \
  SDK_STAT_CACHE_ENABLE=NO 2>&1 | redact_xcodebuild_output

archive_info="$archive_path/Info.plist"
archive_bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:CFBundleIdentifier' "$archive_info")"
archive_version="$(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:CFBundleShortVersionString' "$archive_info")"
archive_build="$(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:CFBundleVersion' "$archive_info")"
[[ "$archive_bundle_id" == "app.driftremote" ]] || { print -u2 "Archive bundle identifier mismatch: $archive_bundle_id"; exit 1; }
[[ "$archive_version" == "$source_version" ]] || { print -u2 "Archive marketing version mismatch: $archive_version"; exit 1; }
[[ "$archive_build" == "$build_number" ]] || { print -u2 "Archive build mismatch: expected $build_number, got $archive_build"; exit 1; }

xcodebuild "${auth_args[@]}" \
  -exportArchive \
  -archivePath "$archive_path" \
  -exportPath "$export_path" \
  -exportOptionsPlist "$repo_root/distribution/ExportOptions.testflight.plist" \
  -allowProvisioningUpdates SDK_STAT_CACHE_ENABLE=NO 2>&1 | redact_xcodebuild_output

ipas=("$export_path"/*.ipa(N))
(( ${#ipas[@]} == 1 )) || { print -u2 "Expected exactly one IPA"; exit 1; }
mv -f "$ipas[1]" "$export_path/DriftRemote.ipa"

# What goes to Apple is signed for the App Store, whole, and as Drift.
signed="$(mktemp -d)"
trap 'rm -rf "$signed"' EXIT
unzip -q "$export_path/DriftRemote.ipa" -d "$signed"
app=("$signed"/Payload/*.app(N))
(( ${#app[@]} == 1 )) || { print -u2 "Expected exactly one app in the IPA"; exit 1; }
codesign --verify --deep --strict "$app[1]"
signature="$(codesign -dvv "$app[1]" 2>&1)"
print -r -- "$signature" | grep -E '^(Authority|Identifier|TeamIdentifier)='
[[ "$signature" == *"Authority=Apple Distribution: "* && "$signature" == *"TeamIdentifier=743GT2AJ24"* ]] \
  || { print -u2 "The IPA is not signed with the team's Apple Distribution certificate"; exit 1; }
granted="$(codesign -d --entitlements - --xml "$app[1]" 2>/dev/null)"
[[ "$(plutil -extract application-identifier raw -o - - <<< "$granted")" == "743GT2AJ24.app.driftremote" ]] \
  || { print -u2 "The IPA's application identifier is wrong"; exit 1; }
[[ "$(plutil -extract get-task-allow raw -o - - <<< "$granted" 2>/dev/null || true)" != "true" ]] \
  || { print -u2 "The IPA is signed for debugging"; exit 1; }
