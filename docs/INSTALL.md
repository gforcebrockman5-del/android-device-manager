# Installation

## Windows

Use Windows 11 and Windows PowerShell 5.1. Extract the entire ADM ZIP to a writable folder. Its app-local runtime supplies Python and Tcl/Tk without installing either system-wide. Obtain the official portable Windows scrcpy distribution with adb.exe and scrcpy.exe. Extract its contents under ADM's tools/scrcpy folder, next to the ADM files, or set ADM_SCRCPY_DIR for the current environment. ADM was exercised with scrcpy 5.0.1. Launch Android Device Manager Universal.exe and keep its BAT and helpers next to it.

## Arch Linux and CachyOS

Review the included PKGBUILD and dependencies, then run makepkg -si in a source checkout or install the verified release package with sudo pacman -U followed by the local package filename. If pacman cannot resolve scrcpy or android-tools, check the configured repositories. Android USB rules may require android-udev. Launch Android Device Manager Universal from the application menu or run adm-universal from a terminal.

Use a separate extraction folder or XDG_CONFIG_HOME to test with an empty registry. Keep platform-specific configuration backups private.

For the [optional Companion preview](PERIPHERALS.md), install the separately signed APK and choose Peripheral Manager for a registered device. On Arch, install libxtst for native X11 input. If a preview panel fails to open on Windows, re-extract the complete package and check the categorized startup diagnostics in Local AppData under adm-universal/startup.log.
