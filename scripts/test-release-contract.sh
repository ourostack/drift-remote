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
jq -e '.channels[0].testflight.build.number == "6" and .channels[0].store.version == "1.1.1"' "$manifest" >/dev/null
jq -e '.channels[0].testflight.build.whatsNew | contains("Build 6") and contains("Connection Help") and contains("foregrounded") and contains("compatibility tests")' "$manifest" >/dev/null
jq -e '.channels[0].testflight.betaApp.description | contains("foreground-controlled") and contains("does not identify the target") and contains("no receiver app or Wi-Fi")' "$manifest" >/dev/null
jq -e '
  .releasePolicy.stage == "developer-only-internal-delivered" and
  .releasePolicy.authority == {
    "appleTechnical":"human-auth-blocked",
    "appleDistribution":"human-auth-blocked",
    "bluetoothSIG":"human-auth-blocked",
    "internalDeliveryDecision":"operator-authorized",
    "internalDeliveryDecisionAt":"2026-08-17T16:35:19Z",
    "uploadAllowed":false,
    "uploadClosure":"successful-upload-consumed"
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
    "successfulUploads":1,
    "buildId":"ff82a34f-9c20-4a65-a107-c3a17ceb3328",
    "uploadedAt":"2026-08-17T09:46:52-07:00",
    "processingState":"VALID",
    "internalBuildState":"IN_BETA_TESTING",
    "targetGroupId":"e3478d27-82bf-4546-8ac1-4064f2434b64",
    "inventoryBeforeUpload":true,
    "reconcileAmbiguousAttemptBeforeRetry":true,
    "retryOnlyAfterAuthoritativeRejectionAndEmptyInventory":true
  }
' "$manifest" >/dev/null
jq -e '
  .releasePolicy.appStore.decision == "operator-authorized" and
  .releasePolicy.appStore.decidedAt == "2026-11-12" and
  .releasePolicy.appStore.releaseType == "AFTER_APPROVAL" and
  .releasePolicy.appStore.released[0] == {"version":"1.0","build":"4","buildId":"2b4d1000-f903-4d41-8ce5-5214a7f449d3","source":"3c33b77"}
' "$manifest" >/dev/null
jq -e '.version.versionString == "1.1.1" and (.localizations["en-US"].whatsNew | contains("Connection Help"))' "$repo_root/distribution/app-store/listing.json" >/dev/null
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
grep -Fq 'Version 1.0 is on the App Store' "$repo_root/README.md"
grep -Fq 'not a claim of Bluetooth qualification' "$repo_root/README.md"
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
grep -Fq 'Build 3 is now `VALID` and `IN_BETA_TESTING`' "$repo_root/docs/distribution-feasibility.md"
grep -Fq 'The support questions remain open evidence for any wider distribution decision; they are not retroactively treated as an internal-upload prerequisite.' "$repo_root/docs/distribution-feasibility.md"
if rg -n 'Unit 5 release alignment is active|Run Unit 5c full exact-head candidate verification|Baseline: `origin/main` at `239f578`|Branch/worktree: `root/roadmap-chain`|Reviewed boundary: exact candidate|another distinct fixed-SHA cold re-review is active|Dispatch a fresh cold reviewer against the exact current pushed head|No PR is open' "$repo_root/AUTOPILOT-STATE.md"; then
  print -u2 "Stale pre-merge recovery state found"
  exit 1
fi
grep -Fq 'Outcome: `INTERNAL_RELEASE_COMPLETE`; version 1.0 build 3 is ready for the existing internal tester on iPhone and iPad.' "$repo_root/AUTOPILOT-STATE.md"
grep -Fq 'Artifact source: merged `main` at `be21200c808c253ea8ac19f4796f5e97ee4e566a`, tree `0299b87957d8a03e92958e273c8f473484f3b8b0`; PR #5 delivered the reviewed feature tree and PR #6 delivered warning-fatal release hygiene.' "$repo_root/AUTOPILOT-STATE.md"
grep -Fq 'Artifact: version 1.0 build 3 IPA SHA-256 `113e6cfd0e346e3b6f916234cdc6fd08b160731fa5a443f2d38a229368f87b61`; signed archive/IPA, manifest, and redacted logs are retained on the build host at `/Users/arimendelow/Projects/_retired-worktree-artifacts/2026-08-16/drift-remote-1.0-build3-be21200`.' "$repo_root/AUTOPILOT-STATE.md"
grep -Fq 'TestFlight delivery: build resource `ff82a34f-9c20-4a65-a107-c3a17ceb3328` is `VALID`, `IN_BETA_TESTING`, and attached only to `Drift Remote Internal`; builds 1/2/3 are attached, the existing tester count remains 1 with state `INSTALLED`, and invitation state is unchanged.' "$repo_root/AUTOPILOT-STATE.md"
grep -Fq 'Authority: Ari explicitly superseded the worker-created written-Apple/SIG prerequisite for this existing internal delivery. The three support routes remain `human-auth-blocked` and optional for now; they stay relevant before wider distribution.' "$repo_root/AUTOPILOT-STATE.md"
grep -Fq 'Physical evidence: build 3 is ready for Ari’s direct iPhone/iPad foreground-recovery, Home, drag, scroll, HDMI, idle-timer, and restoration matrix; no physical result is inferred from TestFlight state.' "$repo_root/AUTOPILOT-STATE.md"
grep -Fq 'Owner: the Release workflow' "$repo_root/AUTOPILOT-STATE.md"
grep -Fq 'Release closure: one upload per build number.' "$repo_root/AUTOPILOT-STATE.md"
grep -Fq 'do not create a group, invite a tester, or alter the existing tester relationship.' "$repo_root/AUTOPILOT-STATE.md"
grep -Fq 'version 1.0 build 4 is live' "$repo_root/AUTOPILOT-STATE.md"
grep -Fq 'External TestFlight stays closed.' "$repo_root/AUTOPILOT-STATE.md"
if rg -n 'Resume only after authenticated private Apple and Bluetooth SIG routes produce written answers' "$repo_root/AUTOPILOT-STATE.md"; then
  print -u2 "Recovery still deadlocks before support submission"
  exit 1
fi
if rg -n 'Gate: Unit 0a|before Unit 1a|Build 2 validates|Build 2 fixes|Unit 6b\.3 final-source-bound coverage is next|Run Unit 6b\.3|distinct fixed-SHA cold re-review is next|Obtain a distinct fixed-SHA cold re-review of the current|Remediation: Unit 6b\.7 is closed|Unit 6b\.7 origin-release preservation is active|Complete Unit 6b\.7 red-to-green verification' "$repo_root/AUTOPILOT-STATE.md" "$repo_root/README.md" "$manifest"; then
  print -u2 "Stale build-2, Unit-0, or Unit-6 recovery state found"
  exit 1
fi
grep -Fq 'source_build_number=' "$repo_root/scripts/archive.sh"
grep -Fq 'source_version=' "$repo_root/scripts/archive.sh"
grep -Fq '"$archive_version" == "$source_version"' "$repo_root/scripts/archive.sh"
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
