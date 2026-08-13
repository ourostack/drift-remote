# TestFlight testing

Use two physical Apple devices. Keep Drift open on the controller. Connect the other iPhone or iPad to the hotel TV with its normal USB-C-to-HDMI adapter, then pair `Drift Remote` from that target’s Settings → Bluetooth screen.

For an iPhone target, first enable Settings → Accessibility → Touch → AssistiveTouch. Pointer and Click are the core experiment. Back sends Escape, Home sends the standard Consumer AC Home command, and Play/Pause sends the standard consumer command; all three remain hardware compatibility candidates because app and OS behavior varies.

In Pairing Help → Compatibility, mark each control Worked or Didn’t work. Those results stay on the controller. Send TestFlight feedback with controller model, target model and iOS version, video app, adapter and TV, control results, and reconnect behavior.

This internal build is ready to install from TestFlight when its server state is `VALID` and attached to `Drift Remote Internal`. Physical HID behavior cannot be established by the simulator and must be recorded through this matrix.
