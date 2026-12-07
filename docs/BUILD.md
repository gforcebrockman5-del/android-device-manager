# Build and package

Run the tests before making release artifacts. Use a clean checkout under a writable directory. The package commands expect an empty staging directory.

- Windows. Run scripts/build-windows.ps1 from Windows PowerShell. The installed .NET Framework C# compiler builds the launcher with the embedded bionic-eye icon. The ZIP contains the application, local modules and installation instructions. Test using a separately sourced scrcpy distribution.
- Arch. Run scripts/stage-arch.py with Python 3, then use makepkg -s in the staged directory from a normal user account. Test with pacman -U on Arch or CachyOS. The staged PKGBUILD references checksummed local source files.
- Android. See [the Companion build guide](../android/companion/README.md) and [the legacy helper instructions](../android/screen-fill-light/README.md). Keep signing keys outside the repository.

Run python scripts/checksums.py against the directory containing the final assets. The tool writes SHA256SUMS.txt for those files. Package timestamps and compiler versions can affect binary hashes.
