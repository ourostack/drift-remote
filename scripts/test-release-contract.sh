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
jq -e '.channels[0].store.screenshots == []' "$manifest" >/dev/null
jq -e '.channels[0].store.exportCompliance == {"usesEncryption":false,"exempt":false}' "$manifest" >/dev/null
jq -e '.channels[0].testflight.build.number == "3"' "$manifest" >/dev/null
jq -e '.channels[0].testflight.build.whatsNew | contains("Build 3") and contains("reconnection") and contains("two-finger Scroll") and contains("local Test Report") and contains("background") and contains("compatibility tests")' "$manifest" >/dev/null
jq -e '.channels[0].testflight.betaApp.description | contains("foreground-controlled") and contains("does not identify the target") and contains("no receiver app or Wi-Fi")' "$manifest" >/dev/null
jq -e '
  .releasePolicy.stage == "developer-only-internal" and
  .releasePolicy.authority == {
    "appleTechnical":"human-auth-blocked",
    "appleDistribution":"human-auth-blocked",
    "bluetoothSIG":"human-auth-blocked",
    "uploadAllowed":false
  } and
  .releasePolicy.testers == {
    "targetExistingGroup":"Drift Remote Internal",
    "createGroups":false,
    "inviteNew":false
  } and
  .releasePolicy.delivery == {
    "version":"1.0",
    "build":"3",
    "maximumSuccessfulUploads":1,
    "inventoryBeforeUpload":true,
    "reconcileAmbiguousAttemptBeforeRetry":true,
    "retryOnlyAfterAuthoritativeRejectionAndEmptyInventory":true
  }
' "$manifest" >/dev/null
if rg -n 'Command-H' "$repo_root/DriftRemote" "$repo_root/README.md" "$repo_root/docs" "$repo_root/distribution"; then
  print -u2 "Legacy Command-H Home claim found"
  exit 1
fi
[[ "$(/usr/libexec/PlistBuddy -c 'Print :NSBluetoothAlwaysUsageDescription' "$info")" == "Drift uses Bluetooth to appear as a remote to another device you choose. It does not scan for or collect data from nearby devices." ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :ITSAppUsesNonExemptEncryption' "$info")" == "false" ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :NSPrivacyTracking' "$privacy")" == "false" ]]
grep -q 'NSPrivacyAccessedAPICategoryUserDefaults' "$privacy"
grep -q 'CA92.1' "$privacy"
grep -Fq 'Drift does not automatically transmit app data.' "$repo_root/PrivacySite/index.html"
grep -Fq 'stored only on this controller' "$repo_root/PrivacySite/index.html"
grep -Fq 'Share Test Report' "$repo_root/PrivacySite/index.html"
grep -Fq 'Share Diagnostics' "$repo_root/PrivacySite/index.html"
grep -Fq 'system share sheet' "$repo_root/PrivacySite/index.html"
grep -Fq 'The recipient and selected provider can access what you send.' "$repo_root/PrivacySite/index.html"
grep -Fq 'Feedback you send to the developer can be accessed by the developer.' "$repo_root/PrivacySite/index.html"
grep -Fq 'OS-provided Bluetooth encryption' "$repo_root/PrivacySite/index.html"
if grep -Fq 'does not collect, store off-device, transmit, sell, or share personal data' "$repo_root/PrivacySite/index.html"; then
  print -u2 "Privacy policy still denies the deliberate local storage and system-share paths"
  exit 1
fi
if grep -Fq 'Only the developer can access this feedback' "$repo_root/PrivacySite/index.html"; then
  print -u2 "Privacy policy overclaims access after an arbitrary share-sheet destination"
  exit 1
fi
grep -Fq 'may connect automatically' "$repo_root/README.md"
grep -Fq 'version 1.0 build 3 candidate' "$repo_root/README.md"
grep -Fq 'foreground-controlled' "$repo_root/README.md"
grep -Fq 'local-only Diagnostics and Test Report' "$repo_root/README.md"
grep -Fq 'simulator tests do not prove' "$repo_root/README.md"
grep -Fq 'HOGP 1.2' "$repo_root/README.md"
grep -Fq 'does not receive an Apple Account identifier' "$repo_root/docs/architecture.md"
grep -Fq 'does not identify the target' "$repo_root/docs/architecture.md"
grep -Fq 'foreground-controlled' "$repo_root/docs/architecture.md"
grep -Fq 'OS-provided Bluetooth encryption' "$repo_root/docs/architecture.md"
grep -Fq 'Automatic diagnostics are bounded and memory-only' "$repo_root/docs/architecture.md"
grep -Fq 'physical Test Report is stored only on the controller' "$repo_root/docs/architecture.md"
grep -Fq 'system share sheet' "$repo_root/docs/architecture.md"
grep -Fq 'iOS does not tell Drift why a target connected' "$repo_root/docs/testing.md"
grep -Fq 'If it does not connect, open Settings › Bluetooth' "$repo_root/docs/testing.md"
grep -Fq 'Foreground → background → foreground' "$repo_root/docs/testing.md"
grep -Fq 'three consecutive reconnects' "$repo_root/docs/testing.md"
grep -Fq 'two-finger Scroll' "$repo_root/docs/testing.md"
grep -Fq 'Test Report' "$repo_root/docs/testing.md"
grep -Fq '`worked`, `failed`, `unknown`, or `not-observable`' "$repo_root/docs/testing.md"
grep -Fq 'HOGP 1.2' "$repo_root/docs/distribution-feasibility.md"
grep -Fq 'Device Information Service or a PnP ID' "$repo_root/docs/distribution-feasibility.md"
[[ "$(grep -c '`human-auth-blocked`' "$repo_root/docs/distribution-feasibility.md")" == "3" ]]
grep -Fq 'one successful build 3 upload' "$repo_root/docs/distribution-feasibility.md"
grep -Fq 'retry only after authoritative rejection and a fresh empty inventory' "$repo_root/docs/distribution-feasibility.md"
if rg -n 'Unit 5 release alignment is active|Run Unit 5c full exact-head candidate verification' "$repo_root/AUTOPILOT-STATE.md"; then
  print -u2 "Stale Unit 5 recovery state found"
  exit 1
fi
grep -Fq 'Reviewed boundary: exact candidate `2f4d6305e456552fe8e6115f5df995a5c3420557` / tree `5286430b3a74ea17c8ff2d6daaba619816534599` received no BLOCKER, four MAJOR, and two MINOR findings in Unit 6a.' "$repo_root/AUTOPILOT-STATE.md"
grep -Fq 'Remediation: Unit 6b.8 is closed by exact pushed red `d9d90bbf5d8287dad0a0f0980604637ef8fdf752` / tree `2ead9fc1882ce866ec5aacf575de01f736654130`, source green `c4144c5f940c3cbde5186a9e031515d6d2277e1b` / tree `e00ba8a3976717973633bb05dd3cce97129a7ea7`, and complete evidence head `51e2350ad5708f6617a0e910e4d411572c9f1d22` / tree `5e1e0e1ad8cf503600581a95c9e39ca4feffce09`; another distinct fixed-SHA cold re-review is active.' "$repo_root/AUTOPILOT-STATE.md"
grep -Fq 'Dispatch a fresh cold reviewer against the exact current pushed head; only a `CONVERGED` verdict may advance to PR and CI.' "$repo_root/AUTOPILOT-STATE.md"
grep -Fq 'No PR is open, no physical success is claimed, and Build 3 upload remains fail-closed.' "$repo_root/AUTOPILOT-STATE.md"
grep -Fq 'Build 3 upload remains fail-closed' "$repo_root/AUTOPILOT-STATE.md"
grep -Fq 'all three private guidance routes remain `human-auth-blocked`' "$repo_root/AUTOPILOT-STATE.md"
if rg -n 'Gate: Unit 0a|before Unit 1a|Build 2 validates|Build 2 fixes|Unit 6b\.3 final-source-bound coverage is next|Run Unit 6b\.3|distinct fixed-SHA cold re-review is next|Obtain a distinct fixed-SHA cold re-review of the current|Remediation: Unit 6b\.7 is closed|Unit 6b\.7 origin-release preservation is active|Complete Unit 6b\.7 red-to-green verification' "$repo_root/AUTOPILOT-STATE.md" "$repo_root/README.md" "$manifest"; then
  print -u2 "Stale build-2, Unit-0, Unit-6b.7, or pre-6b.8 recovery state found"
  exit 1
fi
grep -Fq 'source_build_number=' "$repo_root/scripts/archive.sh"
grep -Fq 'DRIFT_TESTFLIGHT_BUILD_NUMBER:-$source_build_number' "$repo_root/scripts/archive.sh"
grep -Fq 'ApplicationProperties:CFBundleVersion' "$repo_root/scripts/archive.sh"
grep -Fq 'saw_warning=0' "$repo_root/scripts/archive.sh"
grep -Fq '(( saw_warning == 0 ))' "$repo_root/scripts/archive.sh"
if rg -n 'DRIFT_TESTFLIGHT_BUILD_NUMBER:-1|same Apple (ID|Account).*(connect|pair)|because.*Apple Account' "$repo_root/scripts/archive.sh" "$repo_root/DriftRemote" "$repo_root/README.md" "$repo_root/docs" "$repo_root/distribution"; then
  print -u2 "Hard-coded build default or conclusive Apple Account claim found"
  exit 1
fi
if rg -n 'NSBluetoothPeripheralUsageDescription|AGPL|GNU AFFERO' "$repo_root/DriftRemote" "$repo_root/distribution"; then
  print -u2 "Forbidden release string found"
  exit 1
fi
if rg -ni 'controls? (work|continue|remain available).*(in the background|while inactive)|background (remote|control)' "$repo_root/README.md" "$repo_root/docs" "$repo_root/distribution" "$repo_root/PrivacySite"; then
  print -u2 "Background-control promise found"
  exit 1
fi
if rg -ni 'same Apple (ID|Account).*(causes|makes|enables).*(connect|pair)|because.*same Apple (ID|Account)' "$repo_root/README.md" "$repo_root/docs" "$repo_root/distribution"; then
  print -u2 "Apple Account causality claim found"
  exit 1
fi
if rg -ni '(Home|Drag|Scroll).*(worked on hardware|physically passed|confirmed working)' "$repo_root/README.md" "$repo_root/docs" "$repo_root/distribution"; then
  print -u2 "Unproven physical control-success claim found"
  exit 1
fi
