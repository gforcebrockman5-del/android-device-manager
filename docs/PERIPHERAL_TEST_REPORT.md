# Peripheral preview validation

## Physical Android and Windows tests

- The signed development APK installed on the OnePlus 10 Pro as a separate app. Its detected version was 1.0. The original package remained installed. The APK verified with APK Signature Schemes v2 and v3.
- The real OnePlus app negotiated sessions over wired ADB and paired Wireless Debugging. Numeric keypad and macro actions produced the expected events in a recording adapter, and the phone disconnected. The Windows SendInput adapter separately moved and restored the desktop cursor. No user application received test keyboard shortcuts.
- The Windows camera companion opened, verified focus on, and closed the new full-screen Fill Light activity by targeting that activity. The original camera and fill-light applications were left installed. Color calibration and every camera companion control were outside this check.
- A real touch swipe produced trackpad movement events through the recording adapter. Later runs were interrupted by Android UI-dump and connection failures. The dedicated click button and multitouch gestures remain unverified end to end. The phone display timeout was restored. A Samsung was unavailable during testing.

## Automated and packaging checks

- Seven automated tests passed. They cover USB IP recovery, mismatched serial handling, protocol version and one-time code checks, mode validation, held-button release after a disconnect, numeric keypad and macro events, telemetry field filtering and rejection of unsupported macro actions.
- Both Windows batch payloads and their PowerShell helpers were parsed. Launcher resource and batch targets, archive integrity, Arch package metadata and the source checksums were checked.
- The X11 adapter and Arch package were prepared on Windows. Native X11 input, Wayland behavior and pacman installation are still unverified. The Windows candidate carries the same transfer module as the stable source. The access-denied issue encountered staging that module on this PC prevents a full local Windows extraction test.

## Remaining release gates

Test physical trackpad gestures, stylus behavior, concurrent peripherals, camera and transfer coexistence, emergency stop under load, and clean onboarding in the assembled builds. Native OBS state and commands, direct Wayland input, pressure and tilt, per-monitor drawing, dashboard sensor fusion, expanded profile layouts, hard-crash input cleanup and Android-to-PC compatibility outside the tested device remain deferred. Review with the owner before assigning production APK signing or publishing.
