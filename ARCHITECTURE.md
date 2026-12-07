# Architecture

Windows starts with a small C# launcher and a batch file. The batch locates scrcpy and adb, then Windows PowerShell 5.1 loads the embedded dashboard and the adjacent camera and File Manager modules. The camera companion tracks separate scrcpy sessions by saved device and facing. Android shell and screen windows run separately. File Manager runs a separate WinForms process.

Linux uses two Python scripts and Tk, with adb and scrcpy resolved from PATH. The desktop entry starts the manager. The file manager is installed under /usr/lib/adm-universal. Camera video is still produced by scrcpy on both platforms.

Windows stores adm-universal-devices.json beside the launcher. Each row has an Id, Name, USB serial, WiFi endpoint, per-transport resolution and bitrate, FPS and optional per-facing camera defaults. The Linux registry is under the XDG configuration directory at adm-universal/devices.json. It uses name, usb and wifi with optional camera preferences. Registries are platform-specific. Backups and file-manager preferences are user data.

Windows `HardwareId` and Linux `hardware_id` are optional USB-established identity anchors. The resolver verifies a wireless alias against that anchor before saving a replacement endpoint. Display names and camera and peripheral settings stay on their original profile. IPv4 and IPv6 candidate addresses are derived from active PC prefixes and Android interfaces. See [network transports](docs/NETWORK_TRANSPORTS.md) for strict preferences, merge behavior, diagnostics, and session boundaries.

The optional Peripheral Manager runs in a separate local Python/Tk process. Android uses one foreground Java app and short-lived localhost sessions. The desktop uses Windows SendInput or X11 XTEST. The existing camera and file transfer processes keep their own transports. See the [protocol](docs/PERIPHERAL_PROTOCOL.md) for the authorization boundary and event formats.

The desktop reads adm-version.json. Android build constants and Arch version metadata derive from that file. The Windows runtime is app-local and isolated from PATH and site packages. Component launch confirms initialization with a temporary readiness file. Gaming starts a separate scrcpy process and stores its preferences by saved device identity. Virtual Gamepad submits sequenced controller state through the existing authenticated channel and is isolated from PC-to-Android controller forwarding by an exclusive per-user Linux lock.
