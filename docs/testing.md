# What only two real devices can show

Simulators have no Bluetooth. Everything below needs a phone running Drift and a second iPhone or iPad. Write down the date, both devices, their iOS versions and the build. No names, accounts or addresses.

## Two minutes

1. Open Drift on the phone. If the iPad's name shows up, tap it. Wait for Connected, then slide and tap.
2. Tap Home. Did the iPad go Home?
3. Open a search box, tap Type, write "Moon 2". Did the capital and the number arrive?
4. Play something. Try Play/Pause, then Volume +.
5. Lock the phone, unlock it, press Play/Pause. Does it still work?
6. Sleep, Turn off iPad screen. Did it go dark?

Connect, Home, Type and Play/Pause must each be tried once before 1.2 goes to the App Store.

## Everything

| # | Check | What we know |
| --- | --- | --- |
| 1 | Same Apple Account: does the iPad's name show up in Drift, and does tapping it connect? How long does it take? | Untried. Without it, build 1 connected by itself in August 2026. In December the iPad didn't list Drift Remote and connected by itself minutes later; the build wasn't confirmed. |
| 1a | The same, with the iPad's Settings, Bluetooth open, if 1 gets no answer | Untried |
| 1b | Different Apple Accounts: choose Drift Remote in the iPad's Bluetooth list | Untried |
| 1c | Close Drift and open it again: does it connect with no tap? | Untried |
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
| 13 | Connect with build 8 or 1.1.1, update to build 9 or later without deleting Drift, then leave it closed for an hour near the iPad: any crash? Open it: does it connect? | Untried. Build 8 crashed each time iOS started it in the background. |

For an iPhone on the other end, turn on Settings, Accessibility, Touch, AssistiveTouch there first.

## If one fails

Each button is its own press and release, so the others keep working. Its code and whether it's offered are one row in `DriftRemote/Model/RemoteKey.swift`. In Help, "Send details to support" says what the connection was doing. Its `link` part counts devices seen, named and offered, taps, and links opened, and says whether the iPad accepted Drift on a link Drift opened or by itself ([connecting.md](connecting.md)). The App Store can't go back a version, so a fix is a small update.
