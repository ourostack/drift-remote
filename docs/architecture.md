# Architecture

Drift Remote is a native SwiftUI application with one composition boundary, `RemoteCoordinator`. Views send intents to the coordinator; the coordinator owns local session state and delegates Bluetooth work to `HIDPeripheralController`.

The peripheral controller uses public CoreBluetooth APIs to advertise a clean-room HID-over-GATT experiment. It installs Battery and HID services, routes mouse, keyboard, and consumer reports, serializes press/release pairs, and keeps candidate controls unavailable unless the target subscribes to their characteristics. There is no receiver app, networking, analytics, advertising, tracking, or third-party runtime dependency.

Connection and security association are OS-owned. Drift receives Bluetooth subscription events, but it does not receive an Apple Account identifier or an explanation of whether iOS reused prior Bluetooth state. A shared Apple Account may be a useful physical-test variable, not a causal product claim.

The full canonical HID service UUID is deliberately an exploratory TestFlight boundary. If iOS rejects it, Drift shows an honest unsupported state and asks for TestFlight feedback. This build does not claim Bluetooth qualification, App Store readiness, universal device compatibility, or guaranteed pairing.
