# Release manifest

| Artifact | Expected contents |
|---|---|
| Windows x64 ZIP | ADM BAT, C# launcher executable with embedded icon, camera and File Manager PowerShell modules, install instructions, license and notices |
| Arch package | Python manager and File Manager, desktop entry, icon, license, installation notes and dependency metadata |
| Arch source distribution | Local PKGBUILD, checksummed Python and desktop resources, icon, license and installation notes |
| Repository source ZIP | Source, launcher inputs, Android helper source, icon, screenshot, tests, build scripts and documentation |
| Git bundle | Local main branch and v1.1.0 tag for review |
| SHA256SUMS.txt | SHA-256 for each candidate file in the release-assets directory |

Exclude the private Personal edition, registrations, scrcpy and ADB binaries, signing keys and the old APK. The Git bundle is for owner review and does not need to be attached to GitHub. The portable source ZIP does not contain Git metadata.
