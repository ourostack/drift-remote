# Architecture

Drift Remote is a native SwiftUI application with one composition boundary, `RemoteCoordinator`. Views send intents to the coordinator; the coordinator owns local session state and delegates Bluetooth work to `HIDPeripheralController`.

The peripheral controller uses public CoreBluetooth APIs to advertise a clean-room HID-over-GATT experiment. It installs Battery and HID services, routes mouse, keyboard, and consumer reports, serializes press/release pairs, and keeps candidate controls unavailable unless the target subscribes to their characteristics. HID reads, writes, and notifications request OS-provided Bluetooth encryption; Drift does not implement its own transport cryptography. There is no receiver app, networking, analytics, advertising, or tracking. The one package is Ouro HX from ourostack/ouro-ui-apple, Ari's own kit, used only to read the iPhone Duo's fold and hinge; its test helpers fold the Duo simulator in the Duo tour.

Connection and security association are OS-owned. Drift receives Bluetooth subscription events and anonymous in-process central tokens used only for routing, but it does not receive an Apple Account identifier or an explanation of whether iOS reused prior Bluetooth state. It does not identify the target, persist a central identifier, or read target content. A shared Apple Account may be a useful physical-test variable, not a causal product claim.

Product input is foreground-controlled. Inactive/background transitions immediately stop accepting input, cancel local gesture ownership, and suspend the controller state. Foreground return creates a fresh connection epoch, republishes readiness, retries an observed advertising failure, and requires fresh neutral baselines before input reopens. The `bluetooth-peripheral` background declaration permits OS-owned Core Bluetooth lifecycle behavior; it is not a promise that controls work while Drift is inactive.

Automatic diagnostics are bounded and memory-only: they contain connection generations, epochs, roles, baselines, and bounded lifecycle events, never a device name, central identifier, or account identifier. The physical Test Report is stored only on the controller and contains structured controller/target classes, numeric OS versions, association/account observations, workflow results, and bounded optional app/adapter/TV text. Compatibility results remain the canonical control-result source. Nothing is transmitted automatically. Share Test Report and Share Diagnostics create deterministic local bytes and present the system share sheet; data leaves only after the user chooses a destination.

The full canonical HID service UUID is deliberately an exploratory TestFlight boundary. If iOS rejects it, Drift shows an honest unsupported state and asks for TestFlight feedback. The implementation does not publish the HOGP 1.2-required Device Information Service or PnP ID because Drift has no verified assigned vendor identity. This build does not claim Bluetooth qualification, App Store readiness, universal device compatibility, or guaranteed pairing.

## iPhone Duo

`RemoteView` sits in Ouro HX's `OuroFoldReader`, which reports the fold and the hinge on iOS 27.1 and later. `FoldRemoteArrangement` turns that into where the remote's parts go; it is pure and unit tested (`FoldRemoteArrangementTests`). Nothing to touch or read sits on the fold.

| How the Duo is held | What you see |
| --- | --- |
| Shut (cover screen) | One remote that fills the cover: status, trackpad, buttons. |
| Open wide, flat or half open | A book. Status, the gesture legend and the three named buttons on the left page; the trackpad on the right page. |
| Open tall, flat or stood half open on a table | Two halves. Status and the legend on the upper half, which stands; the trackpad and buttons on the lower half, which lies flat like a laptop's. |

Connection Help and Diagnostics open on the left page or the upper half, and the whole remote moves to the other pane, so the trackpad stays live beside the steps, as it does beside the iPad's inspector. Folding or turning the Duo rebuilds the trackpad, which cancels any touch in progress and releases a held drag. Every other iPhone and iPad is laid out as before.

The Duo tour (`.github/workflows/duo-tour.yml`, `DuoTourUITests`) folds a real iPhone Duo simulator through every pose with Xcode's Device Hub, checks each one and keeps pictures. It runs on pull requests that change the layout or the tour, and on demand.
