# Autopilot state

## Exit condition

- Home uses the standards-based Consumer AC Home report and the hold-to-drag interaction always sends a safe mouse-button release.
- The no-dialog connection behavior is explained from source/spec evidence without attributing it to Apple Account sync.
- All focused/full unit and UI tests, iPhone/iPad app-target builds, accessibility checks, screenshots, visual review, archive, and release checks are green with no warnings.
- An independent cold review approves the code and visual evidence; the PR is merged and verified remotely.
- Version 1.0 build 2 is processed, attached to `Drift Remote Internal`, and available in internal TestFlight.
- Run-owned branch/worktree/release artifacts are clean and the continuation scan has no ready in-scope item.

## Current item

- Objective: ship the first post-TestFlight input fixes through internal TestFlight.
- Branch: `root/post-testflight-input-fixes` from fresh `origin/main` at `b0d7aad`.
- Planning: `$DESK/drift-remote/post-testflight-input-fixes/drift-remote/2026-08-13-post-int-smoke-fixes/planning.md`.
- Gate: reviewed doing document is `READY_FOR_EXECUTION`; Unit 0 baseline is complete and Unit 1a is active.
- Evidence: planning converged after two rounds; doing scrutiny converged after granularity, validation, ambiguity, quality, and alternating tinfoil/stranger passes. The frozen baseline records 14/14 unit tests on each simulator and build 1 `VALID` in the exact internal group.

## Next action

- Add and run the focused failing AC Home/capability tests for Unit 1a before changing production behavior.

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

- Pending implementation, merge, publish, and consuming-surface verification.

## Continuation scan

| candidate | classification | evidence | disposition |
| --- | --- | --- | --- |
| Home fix, hold-to-drag, connection copy, build 2 | ready | operator physical feedback + source/spec inspection | active current item |

## Stop condition

Not met: active ready work remains.
