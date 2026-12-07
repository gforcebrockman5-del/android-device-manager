![ADM bionic-eye icon](assets/adm.png)

# Android Device Manager

**Your ex-daily driver's retirement plan.**

ADM gives retired Android hardware a second job. It began as a way to use a OnePlus 10 Pro as a 4K studio camera and grew into a desktop tool for camera capture, screen mirroring, file transfers and device monitoring. ADM is an independent project. Google and Genymobile do not maintain or endorse it.

The optional [ADM Companion preview](docs/PERIPHERALS.md) adds a trackpad, numeric keypad, macro pad, basic absolute pointer, stream hotkeys, fill light and battery measurements. Camera, mirroring and File Manager continue to use the existing ADB and scrcpy workflow.

See [network transport setup](docs/NETWORK_TRANSPORTS.md) to connect over a phone-hosted hotspot, choose a preferred transport, or merge older verified duplicate profiles.

The [Gaming Mode preview](docs/GAMING.md) adds PC-to-Android UHID forwarding, controller-only sessions and separate gaming profiles. An experimental Linux Virtual Gamepad reverses the direction through the optional Companion.

| | Windows | Arch Linux and CachyOS |
|---|---|---|
| Interface | Console dashboard and WinForms companions | Tk device, camera and file-management windows |
| Camera and mirroring | scrcpy over authorized USB or Wi-Fi | scrcpy over authorized USB or Wi-Fi |
| Telemetry | Dashboard battery, thermal and charge trend | Battery status and temperature where available |
| Terminal | ADB shell from ADM | Use the system terminal with adb |

1. Obtain the Universal package and verify it against the supplied SHA-256 checksums.
2. Follow the [Windows or Arch installation instructions](docs/INSTALL.md).
3. Enable USB debugging, approve the computer on the phone and add it in ADM. For network connections, use [wireless pairing](docs/DEVICES.md).

![Clean onboarding in the Tk interface](assets/tk-onboarding.png)

Use the [Camera Studio guide](docs/CAMERA.md) for camera companions, recording, OBS and Screen Fill Light. See the [File Manager guide](docs/FILES.md) for verification and recovery, and the [telemetry and troubleshooting guide](docs/OPERATIONS.md) for thermal data, runtime estimates and terminal access.

Camera capture depends on the Android build and exposed camera modes. Camera concurrency, torch, telephoto, zoom, protected screens and restricted paths vary by device. OBS can capture the scrcpy window. The Windows release offers no native virtual webcam, and ADM currently has no Tailscale integration.

See [security guidance](SECURITY.md), [contribution instructions](CONTRIBUTING.md), [test coverage](TEST_REPORT.md), and [dependency notices](THIRD_PARTY_NOTICES.md). The original ADM source code is licensed under the [Apache License, Version 2.0](LICENSE).
