# Telemetry and troubleshooting

Windows can show battery level, temperature, reported charge limits and a rolling battery trend. Linux presents battery details exposed by the connected device. Missing fields can reflect the firmware or transport. A charger limit is not measured battery current. Runtime estimates depend on stable load, sufficient samples and a readable charge counter. Expect recalibration after cable changes or sleep.

Use the Windows device shell command for an authorized Android terminal. On Linux, run adb -s SERIAL shell from a terminal. Replace SERIAL with the identifier from your local ADB device list.

- Missing device. Check the cable, USB mode, debugging prompt and adb devices -l.
- Wireless reconnection. Confirm that Wi-Fi debugging is enabled, use the current connection port and retry the existing profile. Host firewalls can interfere with discovery.
- Black mirroring output. Test another screen and check device restrictions on protected content.
- Camera refused or stutters. Close competing camera apps, try USB, and verify the lens, resolution and power source.
- Transfer rejected. Test a shared storage directory and check free space.
