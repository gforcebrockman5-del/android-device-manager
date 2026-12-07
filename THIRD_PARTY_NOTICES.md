# Third-party notices and redistribution

The candidate packages contain original ADM code and assets. Scrcpy, ADB, FFmpeg libraries, SDL, libusb, Python, Tk, the .NET Framework and Android SDK tools are obtained through their respective distributors or the operating system.

| Component | Terms to review |
|---|---|
| scrcpy | Upstream [Apache 2.0 license](https://github.com/Genymobile/scrcpy/blob/master/LICENSE) and notices. Download the [official release](https://github.com/Genymobile/scrcpy/releases). |
| ADB | [Platform Tools](https://developer.android.com/tools/releases/platform-tools) and [AOSP ADB source](https://android.googlesource.com/platform/packages/modules/adb/). Review the SDK distribution terms and notices for the actual binary payload. |
| FFmpeg | [LGPL/GPL build-dependent terms](https://ffmpeg.org/legal.html). A bundled build needs exact configuration, corresponding sources and license compliance review. |
| SDL and libusb | [SDL license](https://github.com/libsdl-org/SDL/blob/main/LICENSE.txt) and [libusb license](https://github.com/libusb/libusb/blob/master/COPYING). Review the exact versions if redistributing. |
| Windows launcher | Compiles against Microsoft's installed .NET Framework and Windows Forms. The launcher payload contains no Framework DLL. |
| Linux runtime | Python standard library and Tk, plus OS packages for scrcpy, android-tools and coreutils. See [Python terms](https://docs.python.org/3/license.html), [Tcl/Tk terms](https://www.tcl-lang.org/software/tcltk/license.html) and [coreutils](https://www.gnu.org/software/coreutils/). No pip package is required by ADM. |
| Screen Fill Light | Uses Android framework APIs. Obtain build tools and platform APIs via the Android SDK. Review the SDK terms before redistributing SDK artifacts. |
| Bionic-eye icon | Generated for ADM from an original prompt. Owner approval covers inclusion in the project release. |

The old self-contained Windows bundle remains private. Republishing it would require a separate, exact-binary inventory and verification of license texts, notices, corresponding sources and any platform-tool restrictions. A URL to an upstream project alone does not establish redistribution compliance.

Peripheral Manager uses the Python standard library and Tk. The X11 adapter loads the system libX11 and libXtst at runtime. Their binaries are supplied by the operating system. Windows input uses the system User32 library. The APK contains application code and assets and uses Android framework APIs. No OBS client or SDK is bundled.

The Windows deployment preview includes an isolated CPython 3.12.16 subset, Tcl/Tk 8.6.15, libffi 3.4.4, zlib 1.3.1 and the Windows runtime DLLs supplied with the CPython build. Keep the PSF Windows binary terms and the component notices under runtime with the distribution. Apply their Microsoft Distributable Code terms before external distribution. The preview does not include scrcpy, ADB, FFmpeg, SDL or a Windows controller driver. Arch obtains dependencies from its repositories. Optional python-evdev is distributed separately under its upstream license.
