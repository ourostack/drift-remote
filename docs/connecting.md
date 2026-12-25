# How Drift connects, and what isn't proven

Drift is the keyboard and mouse. In Bluetooth, those advertise and wait, and the iPad does the connecting. Until build 8 that was all Drift did, so a first connection depended on the iPad finding it.

## What goes wrong

On an iPad signed in to the same Apple Account, Drift Remote may never show up in Settings, Bluetooth.

- **Seen here:** in December 2026 an iPad didn't list Drift Remote, then connected by itself minutes later.
- **Reported elsewhere:** a [user of another Bluetooth remote](https://github.com/jqssun/darwin-bt-remote/issues/1) saw the phone vanish from the list on the same account and come back on different ones, while another app still saw it advertising. That app's author reproduced it.
- **Not found:** anything from Apple that says so.

**Likely cause of the wait, not proven:** with nothing in the list to tap, no connection starts until iPadOS opens one to the phone for a reason of its own. The iPad then finds the keyboard on that link.

## What Drift does

It opens the link itself, as [CoreBluetooth lets any app do](https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/connect(_:options:)). The other remote works this way. Its author says to keep the iPad on its Bluetooth settings page while connecting; the person who reported the problem never said whether it helped.

1. Drift publishes its keyboard first, then looks for nearby devices while it's on screen and nothing is connected.
2. It offers the ones Apple made whose names iOS already knows. Devices on one account [share the keys that recognise each other](https://www.usenix.org/system/files/sec21-stute.pdf) (section 4.1.3), so yours should have a name and a stranger's shouldn't. That last part is an inference.
3. A tap opens the link. iPadOS does the pairing and turns on the keyboard. Drift says Connected only when the iPad has subscribed to its reports.
4. After 20 seconds without that, it says so and gives the next thing to try. The link stays, so a late answer still counts.
5. It remembers the device that accepted it, and reaches for that one next time. If that link isn't used within 20 seconds, Drift closes it and waits before trying again, so it can't block the iPad from connecting its own way.

The iPad's own Bluetooth list still works as before, and is the way in on a different account.

## Reading a failure

In Help, "Send details to support" has a `link` part:

| What it says | What it likely means |
| --- | --- |
| `devicesSeen` above 0, `devicesNamed` 0 | iOS gave no names, so there was nothing to tap |
| `taps` above 0, `linksOpened` 0 | The iPad never let the phone connect |
| `linksOpened` above 0, nothing accepted | The link opened, but iPadOS didn't start the keyboard on it |
| `acceptedOnOurLink` | Drift had asked for a link, it was up, and the iPad started using Drift |
| `acceptedUnderAnotherIdentifier` | Probably the same; iOS calls the one device two things |
| `acceptedByItself` | The iPad connected while Drift was asking for no link to it |
| None of the three, but it connected | The iPad connected while Drift's own request was still waiting |

None of these proves that the tap was the cause, because the iPad could have connected at that moment anyway. To find out:

1. On the iPad, choose Forget This Device beside Drift Remote if it's listed.
2. Open Drift and leave it alone for a minute. It shouldn't connect.
3. Tap the iPad's name in Drift, and time how long it takes to say Connected.
4. Do it all once more.

## To undo it

Create `RemoteCoordinator` without a `hostLink` in `DriftRemoteApp.swift`. Drift goes back to waiting.
