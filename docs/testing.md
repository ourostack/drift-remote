# TestFlight testing

Use two physical Apple devices. Keep Drift open on the controller, then wake and unlock the target. It may connect automatically. If it does not connect, open Settings › Bluetooth on the target and choose `Drift Remote`. Connect that target to the hotel TV with its normal USB-C-to-HDMI adapter.

Drift does not use either device’s Apple Account, and iOS does not tell Drift why a target connected. When comparing automatic connection behavior, record whether the devices share an Apple Account without treating that correlation as the mechanism.

For an iPhone target, first enable Settings → Accessibility → Touch → AssistiveTouch. Pointer and Click are the core experiment. Press and hold the trackpad, then move to test Drag. Back sends Escape, Home sends the standard Consumer AC Home command, and Play/Pause sends the standard consumer command; all three remain hardware compatibility candidates because app and OS behavior varies.

In Connection Help → Compatibility, mark each control Worked or Didn’t work. Those results stay on the controller. Send TestFlight feedback with controller model, target model and iOS version, video app, adapter and TV, control results, and reconnect behavior.

This internal build is ready to install from TestFlight when its server state is `VALID` and attached to `Drift Remote Internal`. Physical HID behavior cannot be established by the simulator and must be recorded through this matrix.
