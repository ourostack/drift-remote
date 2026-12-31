# Distribution feasibility

**Assessment date:** 2026-08-17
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

Prepared private packets remain retained in the Desk task evidence. The support questions remain open evidence for any wider distribution decision; they are not retroactively treated as an internal-upload prerequisite. Processing any internal build is not written clearance for the adopted HID service, HOGP conformance, external TestFlight, or public distribution.

## Release decision

On 2026-08-17 Ari explicitly superseded the worker-created written-Apple/SIG prerequisite for the existing developer-only internal group and authorized one upload of the exact retained build-3 IPA, attachment only to `Drift Remote Internal`, and no tester change. Build 3 is now `VALID` and `IN_BETA_TESTING`: App Store Connect build `ff82a34f-9c20-4a65-a107-c3a17ceb3328`, uploaded at `2026-08-17T09:46:52-07:00`, is attached only to group `e3478d27-82bf-4546-8ac1-4064f2434b64`. Builds 1, 2, and 3 are attached; the existing tester count remains one with state `INSTALLED`, and invitation state is unchanged.

This internal delivery is a private compatibility experiment, not a conformance, qualification, external-beta, or App Store readiness claim. Before widening distribution, the decision still needs direct build-3 physical evidence and an explicit resolution of both open questions:

1. Whether Apple supports publishing the adopted HID service through Core Bluetooth for third-party distribution in this use case.
2. Which Bluetooth SIG qualification and legitimate vendor-identity path applies before wider distribution.

No additional tester may be invited, and external TestFlight or App Store distribution may not begin, without a new explicit decision grounded in physical evidence, the authoritative gaps above, and any required qualification work.

## Evidence discipline

- Automatic connection is recorded as observed behavior, never attributed to Apple Account synchronization; Drift receives no such causal signal.
- Build 1 physically proved connection, pointer movement, and click on Ari's iPhone-to-iPad setup.
- Build 2 contains Home and hold-to-drag candidate changes, but their physical result remains unverified until retested. Its observed failure to reconnect after background is consistent with the foreground lifecycle gap repaired in the build-3 candidate; only a physical build-3 loop can validate that repair.
- Simulator tests validate Drift's state machine and UI. They do not prove over-air HID delivery, platform acceptance, TV/video-app behavior, or standards qualification.
- No central identifier, account identifier, device name, credential, report payload, or private signing material belongs in committed evidence.

## Delivery discipline

Before delivery, App Store Connect was inventoried for version 1.0 build 3 and the merged source, generated project, archive, and IPA identities were bound. The target was one successful build 3 upload at most. The upload succeeded once, and a later read-back connection error was reconciled against the server-created `VALID` build without retry. The retained rule remains: retry only after authoritative rejection and a fresh empty inventory. Never create a second successful build 3 delivery.

Attachment remains limited to the exact existing `Drift Remote Internal` developer-only group. Do not create a group, invite a tester, change the tester set, persist tester identifiers, or retry the consumed build-3 upload. Apple/SIG guidance is a wider-distribution gate, not a reason to undo or repeat this completed internal delivery.

## Public release decision

On 2026-11-12 Ari decided to release Drift Remote on the App Store and to fill in its distribution, price, categories, age rating and App Privacy himself through the worker ("oh do it all! for all ages, etc"). That is the explicit decision the section above asks for. The two open questions stay open as risk, not as gates: App Review answers the first one for this app.

What was decided and set in App Store Connect:

- Free, in every territory, including new ones.
- Age rating 4+: every questionnaire item is answered "none" or "no", except that Drift has user-generated content since "Got an idea?" (#67), which Apple also rates 4+.
- Categories: Utilities, then Entertainment.
- Content rights: no third-party content.
- App Privacy: Data Not Collected up to 1.2.3. With "Got an idea?", other user content, photos, a user ID and product interaction (which ideas someone wants, reported or has seen). All are linked to a person, because the idea board keeps them under a code the phone makes. None is used for tracking. It matches `PrivacyInfo.xcprivacy` and the privacy policy.
- Version 1.0 ships build 4, archived from `main` at `3c33b77` so it carries the iPad layout the screenshots show. Build 3 predates that layout.

The listing copy and these decisions live in `distribution/app-store/listing.json`; `scripts/store-frames/check-listing.mjs` keeps them as decided.
