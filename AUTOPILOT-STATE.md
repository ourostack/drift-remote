# Autopilot state

## Exit condition

- Version 1.0 build 3 contains the reviewed epoch-safe Bluetooth state, anonymous local diagnostics and physical-test report, foreground connected-session keep-awake, and deterministic two-finger scrolling.
- Focused/full unit and UI suites, diff coverage, warning-free Debug/Release builds, immutable visual/accessibility review, cold implementation review, CI, merge, signed archive, and App Store validation all pass.
- Private Apple technical, Apple distribution-policy, and Bluetooth SIG guidance requests have a truthful submitted, human-auth-blocked, or unavailable record.
- Build 3 is uploaded and attached only if written Apple and SIG guidance clears this exact developer-only internal stage. Otherwise a validated artifact is retained in `BLOCKED_WAITING_EXTERNAL` state without pretending delivery completed.

## Current item

- Objective: chain Drift Remote's build-3 reliability, diagnostics, scroll, launch-feasibility, review, merge, and conditional release roadmap.
- Baseline: `origin/main` at `239f578`; version 1.0 build 2 remains `VALID` and `IN_BETA_TESTING` in `Drift Remote Internal`.
- Branch/worktree: `root/roadmap-chain` in `/Users/arimendelow/Projects/drift-remote-roadmap-chain`.
- Doing: `/Users/arimendelow/desk/drift-remote/roadmap-chain/drift-remote/2026-08-13-roadmap-chain/doing.md`.
- Reviewed boundary: exact candidate `2f4d6305e456552fe8e6115f5df995a5c3420557` / tree `5286430b3a74ea17c8ff2d6daaba619816534599` received no BLOCKER, four MAJOR, and two MINOR findings in Unit 6a.
- Remediation: Units 6b.1, 6b.2, 6b.4, 6b.5, and 6b.6 are complete; Unit 6b.3 final-source-bound coverage is next.
- Guidance: all three private guidance routes remain `human-auth-blocked`; no case was filed and no spend, legal acceptance, or public post occurred.
- Release: Build 3 upload remains fail-closed until the written Apple/SIG gate opens.
- No PR is open, no physical success is claimed, and Build 3 upload remains fail-closed.

## Next action

- Run Unit 6b.3's source/result-hash-bound coverage oracle, then obtain a distinct fixed-SHA cold re-review before opening the PR. Continue through checks, exact-head review/merge, and merged-main signed archive/App Store validation without uploading while authority is blocked.

## Rules during autopilot

- Preserve the free, local-only, no-account/no-network/no-tracking product boundary and the minimal main surface.
- Treat Apple Account relationship only as self-attested physical-test metadata, never a mechanism or identifier.
- Keep all automatic diagnostics anonymous, bounded, memory-only, and separate from bounded user-authored notes.
- Do not create a Bluetooth SIG membership, accept new legal terms, consume a paid/limited Apple incident, post publicly, pay a fee, or invite another tester without Ari's explicit approval.
- Do not add Device Information/PnP ID using an invented or borrowed vendor identity.
- Development may reach a reviewed, merged, signed, validated build-3 artifact. Upload is fail-closed pending written Apple and SIG clearance recorded in `docs/distribution-feasibility.md`.
- Physical Core Bluetooth, HDMI, TV, video-app, Home, drag, and scroll results remain Ari-owned evidence and are never inferred from simulator tests.

## Recovery

Read this file, the doing document above, `docs/distribution-feasibility.md`, and the active Desk task card. Then fetch `origin/main`, inspect product and Desk status, read any private guidance responses, and resume the first incomplete doing unit without widening distribution authority.

## Current evidence

- The Unit 5 candidate `2f4d6305e456552fe8e6115f5df995a5c3420557` passed the original full candidate matrix before Unit 6a review; its coverage-oracle enforcement is explicitly superseded pending Unit 6b.3 and is not current final evidence.
- Unit 6a's exact-candidate review found already-down touch replay, drag-release reservation exhaustion, fail-open coverage classification, contradictory share ownership, non-global idle leases, and stale recovery truth. The first, second, fourth, fifth, and sixth slices are closed by pushed red→green evidence; coverage remains the sole open remediation slice.
- Current pushed remediation implementations are touch cancellation `9070f34`, drag release `52f47af`, process-global idle lease `0e0560f`, and exact privacy contract `03aaf4a`; full unit suites last passed 200/200 per form factor before the non-Swift privacy/recovery edits.
- Build 1 physical evidence: automatic connection, pointer movement, and click worked on Ari's iPhone-to-iPad setup.
- Build 2 physical evidence: Home and hold-to-drag remain pending retest; background-to-foreground reconnect was observed to fail on build 2 and is a mandatory build-3 physical row.
- Standards decision: HOGP 1.2 requires Device Information/PnP ID; Drift has no verified assigned vendor identity, and upload waits for authoritative Apple/SIG guidance.

## Stop condition

Continue every safe autonomous unit. Stop only at a genuinely human-only authentication/physical-evidence boundary, an unauthorized legal/payment action, or the written-authority upload gate; preserve all completed work and the exact resumption trigger.
