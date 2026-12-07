# Devices and ADB

On Android, enable Developer options, then USB debugging. Connect a data-capable cable, unlock the phone and approve the computer's key prompt. Check adb devices -l. A device listed as unauthorized needs the prompt approved. The Windows first-run prompt offers registration. On Linux, open Add device in the manager.

For wireless debugging, enable it on the phone with both endpoints on the same trusted network. Run adb pair with the pairing address and code shown by Android. Then run adb connect using the connection address and port from the main Wireless debugging screen, or use discovery once paired. The pairing port and connection port can differ. Register the device or edit the original profile to attach both its USB serial and Wi-Fi endpoint.

Use the saved-device controls to edit or remove a profile. Removal only changes ADM's local registry. To revoke pairing, use Android's Wireless debugging settings. Use legacy TCP/IP mode only when necessary on a trusted network. Avoid forwarding ADB ports through a router.

For hotspot onboarding, transport preferences and older duplicate profiles, see [network transports](NETWORK_TRANSPORTS.md).
