# Architecture

Windows starts with a small C# launcher and a batch file. The batch locates scrcpy and adb, then Windows PowerShell 5.1 loads the embedded dashboard and the adjacent camera and File Manager modules. The camera companion tracks separate scrcpy sessions by saved device and facing. Android shell and screen windows run separately. File Manager runs a separate WinForms process.

Linux uses two Python scripts and Tk, with adb and scrcpy resolved from PATH. The desktop entry starts the manager. The file manager is installed under /usr/lib/adm-universal. Camera video is still produced by scrcpy on both platforms.

Windows stores adm-universal-devices.json beside the launcher. Each row has an Id, Name, USB serial, WiFi endpoint, per-transport resolution and bitrate, FPS and optional per-facing camera defaults. The Linux registry is under the XDG configuration directory at adm-universal/devices.json. It uses name, usb and wifi with optional camera preferences. Registries are platform-specific. Backups and file-manager preferences are user data.

A saved USB serial can establish device identity independently of a changing network address. The resolver can verify the hardware serial over an advertised TLS ADB endpoint. With a matching USB transport and a saved IPv4 endpoint, it can update a Wi-Fi interface address while retaining the configured port when discovery is unavailable. An address alone does not establish trust. Keep ADB pairing and authorization enabled.

The optional Peripheral Manager runs in a separate local Python/Tk process. Android uses one foreground Java app and short-lived localhost sessions. The desktop uses Windows SendInput or X11 XTEST. The existing camera and file transfer processes keep their own transports. See the [protocol](docs/PERIPHERAL_PROTOCOL.md) for the authorization boundary and event formats.
