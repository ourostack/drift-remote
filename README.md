# Drift Remote

The iPad is on the hotel TV and you're in bed. Drift turns the iPhone in your hand into its remote: a trackpad, Back, Type, Home, Volume and Play/Pause. The iPad needs no app, because to it Drift is a Bluetooth mouse and keyboard. An iPad can be the remote too, and Drift can steer an iPhone.

There is no account, no analytics and no tracking. Only "Got an idea?" in Help goes online, once someone opens it. Drift works while it is on screen.

Simulators can't send Bluetooth, so a green test says a key is right on this side, never that it did something on another device. [docs/testing.md](docs/testing.md) lists what only two real devices can show and what has been tried. Being on the App Store is not a claim of Bluetooth qualification: HOGP 1.2 asks for a PnP ID that Drift doesn't have, and [docs/distribution-feasibility.md](docs/distribution-feasibility.md) records that and Ari's decision to release.

## Work on it

Xcode 26.6 or newer (27.1 for the iPhone Duo) and XcodeGen. `make bootstrap` generates the project; `make test` runs the unit tests. CI runs those and `RemoteUITests` on every pull request. When a screen changes, Screens also runs Ouro Feel on six iPhones (the largest and smallest first), the iPhone Duo tour and the App Store pictures. A check that already passed on the same app isn't run again (`scripts/checks/needed.mjs`). To run one anyway, start Ouro Feel on every iPhone, Duo tour or Store scenes from the Actions tab.

[docs/architecture.md](docs/architecture.md) says how it fits together. The icon is drawn from `design/icon*.svg` by `scripts/render-icon.sh`.

## Release it

Every change to the app that passes CI on `main` goes to the internal TestFlight group by itself (the Release workflow), with the next build number and no notification. A change to the app adds one line to [`whats-new/`](whats-new/README.md), and TestFlight's What to Test lists the ones new in each build, above `distribution/what-to-test.txt`, which is what testers are asked to try in every build. An automatic design kit update adds no line, so a build with only that says it came without notes. To hold builds, put the reason in `distribution/testflight-held.txt`. The newest build then goes to App Review by itself, and goes live when Apple approves it (the App Store workflow). If a change can affect Bluetooth, the build waits, and an `ipad-try` issue says what changed and how to prove it ([docs/testing.md](docs/testing.md)).

To say what's new in the App Store, set the version in `project.yml`, `distribution/apple-distribution.json` and `distribution/app-store/listing.json`, with What's New, and merge.
