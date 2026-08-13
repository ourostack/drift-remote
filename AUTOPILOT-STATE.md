# Autopilot state

## Exit condition

- Home uses the standards-based Consumer AC Home report and the hold-to-drag interaction always sends a safe mouse-button release.
- The no-dialog connection behavior is explained from source/spec evidence without attributing it to Apple Account sync.
- All focused/full unit and UI tests, iPhone/iPad app-target builds, accessibility checks, screenshots, visual review, archive, and release checks are green with no app-target compiler warnings; expected Xcode no-AppIntents notices are recorded.
- An independent cold review approves the code and visual evidence; the PR is merged and verified remotely.
- Version 1.0 build 2 is processed, attached to `Drift Remote Internal`, and available in internal TestFlight.
- Run-owned branch/worktree/release artifacts are clean and the continuation scan has no ready in-scope item.

## Current item

- Objective: shipped the first post-TestFlight input fixes through internal TestFlight.
- Source: PR #2 merged to `origin/main` at `b557986`.
- Planning: `$DESK/drift-remote/post-testflight-input-fixes/drift-remote/2026-08-13-post-int-smoke-fixes/planning.md`.
- Gate: terminal. CI, cold implementation review, exact-head pre-merge review, both PR merges, signed merged-main archive, App Store validation, upload, processing, internal-group attachment, tester entitlement, metadata read-back, remote-main verification, and run-owned branch/worktree cleanup all passed.
- Evidence: build 2 is `VALID`, `IN_BETA_TESTING`, unexpired, non-encrypted, and explicitly related to `Drift Remote Internal`; the existing tester state is `INSTALLED` with exact app/group entitlement. The merged tree passes 57/57 unit and 12/12 UI tests on each pinned simulator, 600/600 added executable lines are covered, device builds and signed archive succeed, and the 22-image visual gate is `SHIP` with no BLOCKER/MAJOR finding.

## Next action

- Ari can install version 1.0 build 2 and physically retest automatic connection, Home, and hold-to-drag on the iPhone→iPad setup.

## Rules during autopilot

- Preserve the free, local-only, no-account/no-network/no-tracking product boundary.
- Use Consumer AC Home (`0x0223`), not proprietary Apple Globe/Fn emulation.
- Hold for 0.4 seconds within 8 points to arm drag; one haptic confirms button-down; all termination paths send button-up.
- Preserve version 1.0; increment only the internal build number to 2.
- Physical HID success remains Ari's TestFlight verdict; never relabel simulator evidence as physical validation.
- Human stops are limited to a genuinely human-only Apple credential/2FA action or an unrecoverable destructive shared-state action.

## Recovery

Read this file, the planning/doing docs above, and the active task card. Then fetch `origin/main`, inspect `git status`, `gh pr list --repo arimendelow/drift-remote`, App Store Connect delivery state, and resume the exact current gate/unit.

## Terminal evidence

- PR #2: merged at `b557986` after green CI and converged exact-head review.
- State-only PR #3: merged at `1cd8019` after green CI, canonical state audit, and converged exact-head review.
- App Store Connect: version 1.0 build 2 is `VALID`, `IN_BETA_TESTING`, and attached to `Drift Remote Internal`; tester app/group entitlement is present.
- Physical boundary: build 2 is available for retest; Home/drag remain pending hardware verdict and are not represented as physical successes.
- Cleanup: run-owned implementation/state/release worktrees and remote/local implementation/state branches were removed; canonical `main` equals `origin/main` and no run-owned open PR remains.

## Continuation scan

| candidate | classification | evidence | disposition |
| --- | --- | --- | --- |
| Physical build-2 Home/drag retest | hard exception | requires Ari's two physical devices and direct observation of the target | ready for Ari's TestFlight retest |

## Stop condition

Hard no: no ready autonomous product or closeout work remains; the physical retest is a human-only hard exception.
