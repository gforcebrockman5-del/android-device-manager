# Publishing checklist

1. Review the privacy audit, validation report, licensing proposal, icon and dependency strategy. Confirm the owner-approved copyright and publication identity.
2. Complete the clean-package tests and record outcomes. Review the included Tk onboarding screenshot and capture a clean Windows dashboard screenshot if desired. Build and verify the optional APK using the approved signing identity, or explicitly approve a source-only helper release.
3. Verify the final files against SHA256SUMS.txt. Regenerate checksums, review the exact staged files, and amend the local commit and move the local tag if any tracked source changes before publication.
4. After explicit approval, create an empty GitHub repository named android-device-manager. Suggested description is “Repurpose Android devices as cameras, mirrored screens and file-transfer endpoints using ADB and scrcpy.” Suggested topics are android, adb, scrcpy, webcam, obs, powershell, python and arch-linux.
5. Add the repository as origin. Push main and the reviewed v1.1.0 tag. Create a draft release from that tag, paste the release notes and attach the approved Windows ZIP, Arch package and checksum file. Attach any approved source or APK assets. Review the draft before publishing. Enable private vulnerability reporting.
