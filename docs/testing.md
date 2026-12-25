# What only two real devices can show

Simulators have no Bluetooth. Everything below needs a phone running Drift and a second iPhone or iPad. Write down the date, both devices, their iOS versions and the build. No names, accounts or addresses.

## Two minutes

1. Open Drift on the phone and wait for Connected. Slide and tap.
2. Tap Home. Did the iPad go Home?
3. Open a search box, tap Type, write "Moon 2". Did the capital and the number arrive?
4. Play something. Try Play/Pause, then Volume +.
5. Lock the phone, unlock it, press Play/Pause. Does it still work?
6. Sleep, Turn off iPad screen. Did it go dark?

Connect, Home, Type and Play/Pause must each be tried once before 1.2 goes to the App Store.

## Everything

| # | Check | What we know |
| --- | --- | --- |
| 1 | Connects on the same Apple Account, and on different ones | Same account: connected on build 1, August 2026. Different: untried. |
| 2 | Two-finger scroll; hold, then slide, to drag | Untried |
| 3 | Back in a video app | Untried |
| 4 | Home with Apple's documented code | Untried. An older code failed on build 2. |
| 5 | Play/Pause | Untried |
| 6 | Volume on the iPad's speaker, then through the TV cable | Untried |
| 7 | Type: lower case, capitals, symbols, Delete, Return | Untried |
| 8 | Does the iPad hide its keyboard while Drift is connected? Does Help's "Bring it back" show it? | Untried |
| 9 | Turn off iPad screen, then wake it | Untried |
| 10 | Lock the phone, unlock it, press Play/Pause | Failed on build 2. The repair since is untried. |
| 11 | Reconnects the next morning | Untried |
| 12 | Type into an iPad set to a French or German keyboard | Untried |

For an iPhone on the other end, turn on Settings, Accessibility, Touch, AssistiveTouch there first.

## If one fails

Each button is its own press and release, so the others keep working. Its code and whether it's offered are one row in `DriftRemote/Model/RemoteKey.swift`. In Help, "Send details to support" says what the connection was doing. The App Store can't go back a version, so a fix is a small update.
