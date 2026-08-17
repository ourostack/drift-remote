# Distribution feasibility

**Assessment date:** 2026-08-16
**Current boundary:** developer-only experiment; no claim of Bluetooth qualification or App Store distribution readiness

Drift Remote uses public `CBPeripheralManager` APIs to publish a clean-room HID-over-GATT peripheral from an iPhone or iPad. The current build publishes the HID and Battery services. It does not publish the Device Information Service or a PnP ID, and it does not contain a Bluetooth SIG- or USB-IF-assigned vendor identifier.

## Standards gap

The Bluetooth SIG lists [HID over GATT Profile 1.2](https://www.bluetooth.com/specifications/specs/hid-over-gatt-profile-hogp/) as the adopted profile (version date 2026-04-21). HOGP 1.2 section 3 requires the HID, Battery, and Device Information services for an HID Device; sections 3.2 and 3.3 define the Battery and Device Information service requirements. The Device Information requirement includes the PnP ID characteristic.

The [Device Information Service 1.2](https://www.bluetooth.com/wp-content/uploads/Files/Specification/HTML/DIS_v1.2/out/en/index-en.html), adopted 2023-06-21, defines PnP ID in section 3.9. Its Vendor ID Source is either a Bluetooth SIG-assigned Device ID Vendor ID (`0x01`) or a USB-IF-assigned Vendor ID (`0x02`); section 3.9.1.2 says providers should procure one of those identifiers. Drift has no verified right to either identifier, so it must not invent, reuse, or borrow one. Adding a fabricated PnP ID would make the implementation less truthful, not more conformant.

The SIG's [qualification overview](https://www.bluetooth.com/develop-with-bluetooth/qualify/) says all Bluetooth Products must be qualified and that qualification must be complete by the date a product is sold or distributed. It does not answer the narrow question of when a pure iOS software peripheral first distributed only to its developer through an internal TestFlight group enters that obligation. The [fee schedule](https://www.bluetooth.com/fee-schedule/) effective 2026-03-01 lists a USD 12,000 Adopter full-qualification fee and a USD 1,250 Company Identifier fee. No membership, identifier, qualification submission, or payment is authorized by this project.

## Apple platform gap

Apple documents the public [`CBPeripheralManager`](https://developer.apple.com/documentation/corebluetooth/cbperipheralmanager) API, but the public documentation found for this assessment does not expressly confirm that a third-party App Store app may publish the adopted HID service UUID (`0x1812`) for this software-only remote-control use case. Successful behavior on two physical devices proves an experiment works on that tested configuration; it is not platform-distribution approval.

Drift also declares the `bluetooth-peripheral` background mode. That declaration allows Core Bluetooth background behavior described by Apple; it does not justify input while the app is inactive. Product behavior remains foreground-controlled: inactive/background transitions stop accepting input and require a fresh neutral baseline after return.

## Private guidance state

| Route | State | Case |
|---|---|---|
| Apple CoreBluetooth technical support | `human-auth-blocked` | None filed; authenticated private form required, and no paid/limited incident is authorized. |
| Apple distribution-policy support | `human-auth-blocked` | None filed; authenticated private contact form required. |
| Bluetooth SIG qualification support | `human-auth-blocked` | None filed; existing member authentication required, and no membership/terms/fee is authorized. |

Prepared private packets and exact resume triggers are retained in the Desk task evidence. Processing builds 1 and 2 is not written clearance for build 3, the adopted HID service, HOGP conformance, or broader distribution.

## Release decision

Development, tests, review, a signed archive, and App Store validation for version 1.0 build 3 may proceed. Upload or attachment of build 3 is fail-closed until both of these are in writing for this exact app shape and developer-only internal stage:

1. Apple confirms that publishing the adopted HID service through Core Bluetooth is supported for third-party distribution in this use case.
2. The Bluetooth SIG confirms the qualification and vendor-identity path and the exact point at which it applies to developer-only internal TestFlight distribution.

Builds 1 and 2 remain evidence from a private developer experiment. No additional tester may be invited, and external TestFlight or App Store distribution may not begin, without a new explicit decision grounded in the authoritative replies and any required qualification work.

## Evidence discipline

- Automatic connection is recorded as observed behavior, never attributed to Apple Account synchronization; Drift receives no such causal signal.
- Build 1 physically proved connection, pointer movement, and click on Ari's iPhone-to-iPad setup.
- Build 2 contains Home and hold-to-drag candidate changes, but their physical result remains unverified until retested. Its observed failure to reconnect after background is consistent with the foreground lifecycle gap repaired in the build-3 candidate; only a physical build-3 loop can validate that repair.
- Simulator tests validate Drift's state machine and UI. They do not prove over-air HID delivery, platform acceptance, TV/video-app behavior, or standards qualification.
- No central identifier, account identifier, device name, credential, report payload, or private signing material belongs in committed evidence.

## Delivery discipline

Before any delivery, inventory App Store Connect for version 1.0 build 3 and bind the merged source, generated project, archive, and IPA identities. The target is one successful build 3 upload at most. An ambiguous transport result must be reconciled against server state before any retry; retry only after authoritative rejection and a fresh empty inventory. Never create a second successful build 3 delivery.

Attachment is limited to the exact existing `Drift Remote Internal` developer-only group. Do not create a group, invite a tester, change the tester set, or persist tester identifiers. Upload remains prohibited while the private guidance states above are blocked, regardless of archive or validation success.
