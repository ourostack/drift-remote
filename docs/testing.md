# TestFlight testing

Use two physical Apple devices. Keep Drift open on the controller, then wake and unlock the target. It may connect automatically. If it does not connect, open Settings › Bluetooth on the target and choose `Drift Remote`. Connect that target to the hotel TV with its normal USB-C-to-HDMI adapter.

Drift does not use either device’s Apple Account, and iOS does not tell Drift why a target connected. When comparing automatic connection behavior, record whether the devices share an Apple Account without treating that correlation as the mechanism.

## Connection and lifecycle

Test fresh association after forgetting Drift Remote and returning association without forgetting it. For each, record time to Connected and whether Settings was required. Then exercise Foreground → background → foreground and require three consecutive reconnects within 10 seconds without visiting Settings. Leave the target idle for three seconds before the first intentional movement and reject any replayed or stuck input.

Also test target Bluetooth off/on, controller Bluetooth off/on, same-target disconnect/resubscribe, controller relaunch, and observable restoration. Drift is foreground-controlled: input is not expected while inactive, but returning to the foreground must recover automatically. If the older build 2 loses its connection and does not return, record that separately; build 3 is the candidate containing the lifecycle repair.

## Controls and hotel workflow

For an iPhone target, first enable Settings → Accessibility → Touch → AssistiveTouch. Pointer and Click remain the core experiment. Press and hold the trackpad, then move to test Drag. Use two fingers in a real scrolling list or video app to test two-finger Scroll direction, responsiveness, accidental activation, and one-touch-to-two-touch takeover. Back sends Escape, Home sends the standard Consumer AC Home command, and Play/Pause sends the standard consumer command; all remain hardware compatibility candidates because app and OS behavior varies.

Run the HDMI workflow end to end: launch video, play/pause, leave and return, then sleep and wake. On both iPhone and iPad controllers, verify the screen stays awake only while Drift is foreground-visible and a target accepts input, then restores the prior idle-timer value on disconnect, background, and teardown.

## Local evidence and privacy

In Connection Help → Compatibility, mark each control Worked or Didn’t work. Open Test Report to record controller/target class and numeric OS, fresh/returning association, Apple Account observation, connect/reconnect/interruption recovery, video launch/playback/sleep-wake, and optional app/adapter/TV context. Use `worked`, `failed`, `unknown`, or `not-observable` for the separately transcribed physical matrix; the in-app report offers Worked, Failed, and Unknown. Never put a device name, account identifier, central identifier, contact detail, or credential in durable evidence.

Diagnostics are generated locally from bounded transport state. Share Test Report or Share Diagnostics only after reviewing the preview; the system share sheet is a deliberate user action. Do not commit a raw user-authored report. Durable evidence may contain scrubbed automatic diagnostics plus a separately reviewed matrix.

This developer-only internal build is ready to install from TestFlight only when its exact server build is `VALID` and attached to the existing `Drift Remote Internal` group. Physical HID behavior cannot be established by the simulator and must be recorded through this matrix. No physical Drag, Scroll, Home, playback, reconnect, restoration, or HDMI result is inferred from green simulator tests.
