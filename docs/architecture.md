# How Drift fits together

A SwiftUI app with one place where everything meets: `RemoteCoordinator`. Screens tell it what was touched. It decides what that means and hands Bluetooth to `HIDPeripheralController`, which knows nothing about screens.

| Part | What it does |
| --- | --- |
| `Model/RemoteKey.swift` | One table: each button, the code it sends and whether it's offered. To hide or change a button, edit its row. |
| `Model/KeyStroke.swift` | Letters as keys on a US keyboard, and the queue that sends them one at a time. |
| `Model/NightWatch.swift` | When the phone goes dark and when it may lock. |
| `Model/RemoteSession.swift` | What the connection is doing, and the words for it. |
| `Bluetooth/HIDPeripheralController.swift` | The Bluetooth keyboard and mouse: what's published, who's connected, and every press followed by its release. |
| `Bluetooth/HostLink.swift` | Starting a connection to a nearby device from here: what's offered, what's opened, and what's remembered. |
| `UI/RemoteLayout.swift` | How the remote uses each screen's shape. |

## Bluetooth

Drift offers Battery and HID services through CoreBluetooth. HID reads, writes and notifications ask for the system's own Bluetooth encryption. A button is offered only when the other device has subscribed to the report it goes on.

Pairing belongs to iOS. Drift sees an identifier made up for this app, never an Apple Account or what's on the other screen, and it can't tell why iOS connected.

While it waits, and only while it's on screen, Drift also looks for nearby devices whose names iOS already knows, and opens a link to one someone taps or one that accepted Drift before. It never opens one to a device it merely found. Names stay in memory, and only the last device's identifier is saved. [connecting.md](connecting.md) says why, and what isn't proven.

Drift accepts input only while it's on screen. Leaving it stops everything held, drops anything still to be typed and lets go of every key; if iOS refuses a release at that moment, it goes at the next chance. Coming back starts a new connection epoch and sends every key up before taking input. The Bluetooth background mode is for that housekeeping, not for control while Drift is away.

Drift asks iOS for Bluetooth only once it's on screen, and never asks iOS to save its Bluetooth state. Builds up to 8 did ask. iOS then started Drift in the background to hand the services back, and CoreBluetooth crashed it before any of Drift's code ran: it refuses a descriptor with a 16-byte identifier, like Drift's report references, when the saved copy has no data in it. What that costs: if iOS closes Drift while it's away, the other device can reconnect only after someone opens Drift again.

Typed keys wait in order. Each goes only when the last has gone down and come up. A key is never sent to a different connection from the one it was typed for, and nothing typed is stored or logged.

## iPhone Duo

`RemoteView` sits in Ouro HX's `OuroFoldReader`, with `flatFoldSplits` on, so nothing lies on the crease even when the Duo is flat.

| How it's held | What you see |
| --- | --- |
| Shut | The whole remote on the cover |
| Open like a book | The trackpad on one page, the buttons on the other. The menu swaps them. |
| Open tall, flat or standing | The whole remote on the lower half |

`DuoTourUITests` folds a real Duo simulator through every pose, with the keyboard up as well, and keeps pictures.

## What leaves the device

Two things, both from Help:

- **A small file for support:** versions, connection states and whether Type was used. It leaves only through the share sheet.
- **"Got an idea?":** the words and picture someone sends, which ideas they want, report or have seen, and a random code the phone makes the first time they do any of that. Opening the page loads the ideas from Ouro's service. Once the phone has a code, opening Help also looks for an answer. Nothing goes before then, and nothing they are still writing goes before Send: `DriftIdeas.swift` switches off the kit's search for what's on the paper (`store.find = nil`).

`scripts/checks/goes-online.mjs` stops a change to what "Got an idea?" sends, in Drift or in Ouro UI, until someone has read it against what Drift tells people.
