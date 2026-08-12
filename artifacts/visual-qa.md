# Drift Remote visual QA

Date: 2026-08-12

## Evidence matrix

- Devices: iPhone 17 Pro and iPad Pro 13-inch (M5), iOS/iPadOS 26.4 simulators.
- Appearance: the product intentionally requests dark appearance on every surface.
- States captured on both devices: permission primer, ready to pair, connected, disconnected, pairing help, HID service rejection, mixed compatibility results, mouse-only connected, and Boot Mode connected.
- Responsive coverage: portrait screenshots from `scripts/capture-screenshots.sh`; landscape layout and hit targets captured by `RemoteUITests.testConnectedLandscapeLayout` on both devices.
- Interaction coverage: setup continuation, pairing help, trackpad presence, capability availability, and Back/Home/Play-Pause hit targets are exercised by UI tests.

The PNG evidence is intentionally generated and ignored from git. Run `./scripts/capture-screenshots.sh` to recreate it under `artifacts/screenshots/`.

## Absurdity ledger

| Finding | Severity | Resolution |
| --- | --- | --- |
| The root accessibility identifier replaced identifiers on child controls. | High | Moved the fixture marker to a transparent overlay element and retained explicit child identifiers. |
| The trackpad accessibility element swallowed the permission-primer button. | High | Changed the trackpad to contain its accessibility children; UI tests now prove both surfaces are reachable. |
| Setup and failure details truncated to ellipses in the iPhone status header. | Medium | Allowed two-line status detail and gave the header enough height. |
| “What this build can control” truncated in the iPhone large navigation title. | Medium | Shortened the title to “What works.” |
| Repeated “Beta” captions and duplicate trackpad instructions made the primary remote busier than the intended Apple-like surface. | Medium | Removed those captions from the remote; Beta status remains explicit in Compatibility and accessibility labels. |
| A one-second capture delay occasionally caught a transient dimming frame. | Low | Increased the deterministic capture dwell to two seconds. |

## Gate result

The final inspected surfaces have no clipping, overlap, truncation, accidental horizontal scrolling, unreadable contrast, or non-hittable primary controls in the tested matrix. Pairing and compatibility sheets remain deliberately denser than the primary remote, but preserve clear hierarchy and minimum 44-point actions.

Fresh-review verdict: **PASS for internal TestFlight.** The independent reviewer found no ship-blocking visual changes and confirmed that the focused iPad footprint, sparse iPhone remote, disabled states, and secondary sheets all match the intended clean Apple Remote-inspired hierarchy.
