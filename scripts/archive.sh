#!/bin/zsh
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/.." && pwd)"
archive_path="$repo_root/build/apple/DriftRemote.xcarchive"
export_path="$repo_root/build/apple/testflight"
build_number="${DRIFT_TESTFLIGHT_BUILD_NUMBER:-1}"
config_path="${APPLE_DISTRIBUTION_KIT_CONFIG:-$HOME/Library/Application Support/AppleDistributionKit/app-store-connect/config.json}"
key_id=""
issuer_id=""
key_path=""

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
  while IFS= read -r line; do
    [[ -n "$key_path" ]] && line="${line//$key_path/<redacted-key-path>}"
    [[ -n "$key_id" ]] && line="${line//$key_id/<redacted-key-id>}"
    [[ -n "$issuer_id" ]] && line="${line//$issuer_id/<redacted-issuer-id>}"
    print -r -- "$line"
  done
}

rm -rf "$archive_path" "$export_path"
mkdir -p "$(dirname "$archive_path")" "$export_path"

xcodebuild "${auth_args[@]}" \
  -project "$repo_root/DriftRemote.xcodeproj" \
  -scheme "DriftRemote iPhone" \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath "$archive_path" \
  archive -allowProvisioningUpdates \
  DEVELOPMENT_TEAM=743GT2AJ24 CURRENT_PROJECT_VERSION="$build_number" \
  SDK_STAT_CACHE_ENABLE=NO 2>&1 | redact_xcodebuild_output

xcodebuild "${auth_args[@]}" \
  -exportArchive \
  -archivePath "$archive_path" \
  -exportPath "$export_path" \
  -exportOptionsPlist "$repo_root/distribution/ExportOptions.testflight.plist" \
  -allowProvisioningUpdates SDK_STAT_CACHE_ENABLE=NO 2>&1 | redact_xcodebuild_output

ipas=("$export_path"/*.ipa(N))
(( ${#ipas[@]} == 1 )) || { print -u2 "Expected exactly one IPA"; exit 1; }
mv -f "$ipas[1]" "$export_path/DriftRemote.ipa"
