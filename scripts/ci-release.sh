#!/usr/bin/env bash
# The CI half of a release (.github/workflows/release.yml). Archives the commit it is given at the version and build
# in project.yml, uploads the IPA once and waits until App Store Connect has processed it. It never uploads a build
# number App Store Connect already has. Staging the listing and sending it to App Review come after, from
# distribution/app-store/listing.json.
#
# Inputs (environment):
#   APPLE_DISTRIBUTION_KIT_BIN, APPLE_DISTRIBUTION_KIT_CONFIG   the pinned kit and its App Store Connect key config
#   KIT_WHY                                                      who asked for the upload; the kit records it
#   DRIFT_ARTIFACT_DIR                                           where answers and logs are kept
# No key, token or issuer ID is printed: scripts/archive.sh redacts xcodebuild, and the upload answer is scrubbed.
set -euo pipefail
cd "$(dirname "$0")/.."

MANIFEST="distribution/apple-distribution.json"
out="${DRIFT_ARTIFACT_DIR:-$PWD/build/ci-release}"
mkdir -p "$out"

fail() { echo "ci-release: $*" >&2; exit 1; }
kit() { node "$APPLE_DISTRIBUTION_KIT_BIN" "$@"; }
asc_get() { kit asc get "$@" --config "$APPLE_DISTRIBUTION_KIT_CONFIG" --json; }

for v in KIT_WHY APPLE_DISTRIBUTION_KIT_BIN APPLE_DISTRIBUTION_KIT_CONFIG; do
  [[ -n "${!v:-}" ]] || fail "$v is not set"
done

key_id="$(jq -er .keyId "$APPLE_DISTRIBUTION_KIT_CONFIG")"
issuer_id="$(jq -er .issuerId "$APPLE_DISTRIBUTION_KIT_CONFIG")"
key_path="$(jq -er .privateKeyPath "$APPLE_DISTRIBUTION_KIT_CONFIG")"
bundle_id="$(jq -er .app.bundleId "$MANIFEST")"
provider_id="$(jq -er .team.providerPublicId "$MANIFEST")"
version="$(awk '$1 == "MARKETING_VERSION:" { gsub(/"/, "", $2); print $2; exit }' project.yml)"
build="$(awk '$1 == "CURRENT_PROJECT_VERSION:" { gsub(/"/, "", $2); print $2; exit }' project.yml)"
[[ "$version" =~ ^[0-9]+(\.[0-9]+)+$ ]] || fail "could not read MARKETING_VERSION from project.yml"
[[ "$build" =~ ^[0-9]+$ ]] || fail "could not read CURRENT_PROJECT_VERSION from project.yml"

# 1. Read App Store Connect first: a build number that is already there is never uploaded again.
asc_get --path /v1/apps --query "filter[bundleId]=$bundle_id" --query limit=1 > "$out/asc-app.json"
app_id="$(jq -r '.result.data[0].id // empty' "$out/asc-app.json")"
[[ -n "$app_id" ]] || fail "no App Store Connect app for $bundle_id"
asc_get --path /v1/builds --query "filter[app]=$app_id" --query "filter[version]=$build" --query limit=5 > "$out/asc-builds-before.json"
existing="$(jq -r '[.result.data[]?.id] | join(",")' "$out/asc-builds-before.json")"
[[ -z "$existing" ]] || fail "App Store Connect already has build $build ($existing). Raise CURRENT_PROJECT_VERSION in project.yml."
echo "Releasing Drift Remote $version ($build) from $(git rev-parse --short HEAD)"

# 2. Archive and export. scripts/archive.sh checks the archive's bundle, version and build, and fails on a warning.
DRIFT_TESTFLIGHT_BUILD_NUMBER="$build" ./scripts/archive.sh > "$out/archive.log" 2>&1 \
  || { tail -120 "$out/archive.log"; fail "archive failed"; }
ipa="build/apple/testflight/DriftRemote.ipa"
[[ -f "$ipa" ]] || fail "no IPA at $ipa"
ipa_build="$(unzip -p "$ipa" 'Payload/*.app/Info.plist' | plutil -extract CFBundleVersion raw -o - - 2>/dev/null || true)"
ipa_version="$(unzip -p "$ipa" 'Payload/*.app/Info.plist' | plutil -extract CFBundleShortVersionString raw -o - - 2>/dev/null || true)"
[[ "$ipa_build" == "$build" && "$ipa_version" == "$version" ]] || fail "the IPA is ${ipa_version:-unknown} (${ipa_build:-unknown}), expected $version ($build)"
shasum -a 256 "$ipa" | tee "$out/DriftRemote.ipa.sha256"

# 3. Upload once, without altool's own hour-long wait: step 4 judges the build by its processing state.
upload_ok=true
kit xcode run --why "$KIT_WHY" --kind altool-upload --mode apply --package-path "$ipa" --platform ios --no-wait \
  --api-key "$key_id" --api-issuer "$issuer_id" --p8-file-path "$key_path" \
  --provider-public-id "$provider_id" --json > "$out/altool-upload.raw" || upload_ok=false
jq --arg k "$key_id" --arg i "$issuer_id" \
  'def scrub: reduce ([$k, $i][] | select(length > 0)) as $s (.; split($s) | join("[REDACTED]"));
   del(.command, .argv, .args) | if type == "object" then (.stdout, .stderr) |= (if type == "string" then scrub else . end) else . end' \
  "$out/altool-upload.raw" > "$out/altool-upload.json" 2>/dev/null || : > "$out/altool-upload.json"
: > "$out/altool-upload.raw"
if [[ "$upload_ok" == false ]]; then
  upload_log="$(jq -r '[.stdout, .stderr] | map(strings) | join("\n")' "$out/altool-upload.json" 2>/dev/null || true)"
  grep -q 'UPLOAD SUCCEEDED' <<< "$upload_log" && ! grep -q 'UPLOAD FAILED' <<< "$upload_log" \
    || { cat "$out/altool-upload.json"; fail "upload failed"; }
  echo "::warning::altool logged UPLOAD SUCCEEDED but exited non-zero; the processing state decides."
fi
date -u +%FT%TZ > "$out/uploaded-at.txt"

# 4. Wait for processing (up to an hour).
build_id=""
for attempt in $(seq 1 120); do
  asc_get --path /v1/builds --query "filter[app]=$app_id" --query "filter[version]=$build" \
    --query "filter[preReleaseVersion.version]=$version" --query limit=5 > "$out/asc-build-poll.json" || true
  state="$(jq -r '[.result.data[]?.attributes.processingState] | unique | join(",")' "$out/asc-build-poll.json" 2>/dev/null || true)"
  build_id="$(jq -r '.result.data[]? | select(.attributes.processingState == "VALID") | .id' "$out/asc-build-poll.json" 2>/dev/null | head -1)"
  [[ -n "$build_id" ]] && break
  [[ "$state" == *FAILED* || "$state" == *INVALID* ]] && fail "App Store Connect processing ended $state"
  echo "build $build not processed yet (state=${state:-not listed}, check $attempt/120)"
  sleep 30
done
[[ -n "$build_id" ]] || fail "build $build was not processed within an hour"

jq -n --arg sourceSha "$(git rev-parse HEAD)" --arg version "$version" --arg buildNumber "$build" --arg buildId "$build_id" \
  --arg uploadedAt "$(cat "$out/uploaded-at.txt")" --arg processedAt "$(date -u +%FT%TZ)" \
  --arg ipaSha256 "$(cut -d' ' -f1 "$out/DriftRemote.ipa.sha256")" \
  '{sourceSha:$sourceSha, version:$version, buildNumber:$buildNumber, buildId:$buildId, processingState:"VALID",
    uploadedAt:$uploadedAt, processedAt:$processedAt, ipaSha256:$ipaSha256}' | tee "$out/release-summary.json"
echo "Drift Remote $version ($build) is processed: $build_id"
