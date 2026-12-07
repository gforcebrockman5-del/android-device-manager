# Installation

## Windows

Use Windows 11 and Windows PowerShell 5.1. Extract the entire ADM ZIP to a writable folder. Download and extract an official Windows scrcpy release that supplies adb.exe and scrcpy.exe. Either place the complete scrcpy distribution beside the ADM files or set ADM_SCRCPY_DIR to the extracted scrcpy directory before launching ADM. ADM has previously been exercised with scrcpy 5.0.1. Launch Android Device Manager Universal.exe and keep the matching BAT and PowerShell helpers next to it.

## Arch Linux and CachyOS

Review the included PKGBUILD and dependencies, then run makepkg -si in a source checkout or install the verified release package with sudo pacman -U followed by the local package filename. If pacman cannot resolve scrcpy or android-tools, check the configured repositories. Android USB rules may require android-udev. Launch Android Device Manager Universal from the application menu or run adm-universal from a terminal.

Use a separate extraction folder or XDG_CONFIG_HOME to test with an empty registry. Keep platform-specific configuration backups private.

For the [optional Companion preview](PERIPHERALS.md), install the separately signed APK and choose Peripheral Manager for a registered device. On Windows install Python 3.10+ with Tk for that panel. On Arch, install libxtst for native X11 input.
