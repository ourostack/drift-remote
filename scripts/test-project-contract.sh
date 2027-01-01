#!/bin/zsh
# What the App Store and people's privacy rest on, checked in the project itself. Behaviour is checked by the tests.
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { print -u2 "$1"; exit 1; }
info="DriftRemote/Resources/Info.plist"
plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$2" 2>/dev/null; }

[[ -n "$(plist NSBluetoothAlwaysUsageDescription "$info")" ]] || fail "Say why Drift needs Bluetooth"
[[ "$(plist UIBackgroundModes:0 "$info")" == "bluetooth-peripheral" ]] || fail "The Bluetooth background mode is gone"
[[ "$(plist ITSAppUsesNonExemptEncryption "$info")" == "false" ]] || fail "The encryption answer changed"
[[ "$(plist UIUserInterfaceStyle "$info")" == "Dark" ]] || fail "Drift would flash white in a dark room"
privacy="DriftRemote/Resources/PrivacyInfo.xcprivacy"
[[ "$(plist NSPrivacyTracking "$privacy")" == "false" ]] || fail "The privacy manifest claims tracking"
# The idea board keeps all of it under a code the phone makes, so all of it is linked.
for kind in OtherUserContent PhotosorVideos UserID ProductInteraction; do
  grep -A2 "NSPrivacyCollectedDataType$kind<" "$privacy" | grep -q "<true/>" || fail "The privacy manifest must say the idea board keeps $kind, linked to a person"
done
jq -e '[.. | objects | select(has("collectsData")) | .collectsData] == [true]' distribution/apple-distribution.json >/dev/null || fail "distribution/apple-distribution.json must say Drift collects data: ideas"
grep -q 'is never kept, except an idea you send us\.' DriftRemote/UI/HelpView.swift || fail "Help must say an idea is kept"
grep -q 'CA92.1' "$privacy" || fail "The privacy manifest must say why Drift uses UserDefaults"

grep -q 'PRODUCT_BUNDLE_IDENTIFIER: app.driftremote$' project.yml
grep -q 'TARGETED_DEVICE_FAMILY: "1,2"' project.yml

# Without a pin, Ouro Feel can pass on one version of the kit and TestFlight get another. needed.mjs relies on it too.
grep -A3 'url: https://github.com/ourostack/ouro-ui-apple$' project.yml | grep -qE '^ *(exactVersion|revision): ' || fail "Pin Ouro UI for Apple to one version in project.yml"

# One version and one build number, everywhere a release reads them.
version="$(sed -n 's/^ *MARKETING_VERSION: "\(.*\)"/\1/p' project.yml)"
build="$(sed -n 's/^ *CURRENT_PROJECT_VERSION: "\(.*\)"/\1/p' project.yml)"
[[ "$(grep -c "CURRENT_PROJECT_VERSION = $build;" DriftRemote.xcodeproj/project.pbxproj)" == "2" ]] || fail "Run ./scripts/bootstrap.sh: the project isn't build $build"
[[ "$(grep -c "MARKETING_VERSION = $version;" DriftRemote.xcodeproj/project.pbxproj)" == "2" ]] || fail "Run ./scripts/bootstrap.sh: the project isn't version $version"
jq -e --arg v "$version" --arg b "$build" '.channels[0].store.version == $v and .channels[0].testflight.build.number == $b' distribution/apple-distribution.json >/dev/null || fail "distribution/apple-distribution.json isn't $version ($build)"
jq -e --arg v "$version" '.version.versionString == $v' distribution/app-store/listing.json >/dev/null || fail "The listing isn't $version"

# iOS hands saved services back before Drift's own code runs, and a failure there crashes Drift each time it starts.
if grep -rn 'RestoreIdentifierKey' DriftRemote --include='*.swift'; then
  fail "Don't ask iOS to save Bluetooth state: Drift crashed in the background while it was handed back"
fi

# Only "Got an idea?" goes online, through Ouro UI (AGENTS.md).
if grep -rnE 'https?://|URLSession|AsyncImage|import Network|WKWebView|ATTrackingManager|FirebaseApp' DriftRemote --include='*.swift'; then
  fail "Only an idea someone sends may go online"
fi
