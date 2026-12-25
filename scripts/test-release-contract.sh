#!/bin/zsh
# What a release may do and what Drift's public words may say.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { print -u2 "$1"; exit 1; }
manifest="distribution/apple-distribution.json"
listing="distribution/app-store/listing.json"

jq -e '.app.bundleId == "app.driftremote" and .team.teamId == "743GT2AJ24"' "$manifest" >/dev/null || fail "Wrong app or team"
jq -e '[.channels[0].testflight.groups[].name] == ["Drift Remote Internal"]' "$manifest" >/dev/null || fail "Only the one TestFlight group"
jq -e '.releasePolicy.appStore.releaseType == "AFTER_APPROVAL"' "$manifest" >/dev/null || fail "Releases go out once approved"
jq -e '.channels[0].store.exportCompliance == {"usesEncryption":false,"exempt":false}' "$manifest" >/dev/null || fail "The encryption answer changed"

public=("$listing" distribution/app-store/frames/spec.json README.md docs)
says() { grep -rniE "$1" $public; }
if says '(home|drag|scroll|type|typing|volume|lock).{0,40}(worked on hardware|physically passed|confirmed working)'; then fail "Nobody has shown that"; fi
if says 'Bluetooth.{0,3} (certified|qualified)|certified (by|for) Bluetooth'; then fail "Drift is not Bluetooth qualified"; fi
if says 'same Apple (ID|Account).*(causes|makes|enables).*(connect|pair)'; then fail "Nobody knows why it connects by itself"; fi
if says 'under a minute|works (with|in) every'; then fail "Nobody has timed or shown that"; fi
if jq -r '.localizations[][], .review.notes' "$listing" | grep -niE '\bbeta\b|What Works|Test Report|Diagnostics|Connection Help'; then fail "The listing names something 1.2 took out"; fi
if grep -rnE 'AGPL|GNU AFFERO' DriftRemote distribution; then fail "No copyleft code"; fi

# Signing the archive makes a certificate on an empty runner, and revoking it emails Ari.
grep -q 'archive CODE_SIGNING_ALLOWED=NO' scripts/archive.sh || fail "The archive must stay unsigned: the export signs it"
[[ "$(grep -c -- '-allowProvisioningUpdates' scripts/archive.sh)" == 1 ]] || fail "Only the export may ask Apple for signing"
