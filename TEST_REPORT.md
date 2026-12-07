# Release candidate validation

The [Peripheral Expansion test report](docs/PERIPHERAL_TEST_REPORT.md) covers the newer v1.2 preview independently.
See the [network topology checkpoint tests](docs/NETWORK_TEST_REPORT.md) for transport and hotspot coverage.
See the [deployment and gaming check](docs/GAMING_TEST_REPORT.md) for the Windows runtime, UHID, and virtual controller coverage.

## Physical Android device on the Windows test host

- Windows first-run registration logic accepted a newly created test profile via USB and wrote the disposable registry. The prompts were driven by a test fixture. The console dashboard and camera-companion buttons were outside this test.
- The Windows transfer module pushed a synthetic file by USB and pulled it through the same device's paired Wireless Debugging endpoint. Both stages reported SHA-256 verification and the downloaded file matched the original. The temporary Android file was removed. The direct test used the existing module after confirming the candidate carried the same bytes.
- ADB returned a USB battery reading and executed a test command over the wireless terminal. These were transport tests. They did not exercise dashboard rendering or the terminal menu.
- The installed upstream scrcpy produced a rear camera preview requested at 1080p and 30 fps. The hardware decoder reported an aligned 1920 × 1088 texture and the preview reached 30 fps. This was a short, direct scrcpy test.

## Automated and visual checks

- The rebuilt Windows launcher invoked its expected adjacent batch file in a fixture. Windows PowerShell parsed the dashboard and companion scripts, and both archives and the Git source tree were inspected against the distribution manifest.
- Two automated Python tests covered USB-based address changes and rejection of a mismatched wireless hardware serial, including registry behavior. The Tk interface ran with an empty profile on the Windows test host and supplied the onboarding screenshot. It was not an Arch desktop test.
- The Arch staging PKGBUILD checksums, candidate package metadata, permissions, icon, desktop entry and manifest digests were checked. The package was assembled from the reviewed file list on Windows. Native makepkg, pacman installation and dependencies, desktop launching, camera controls and file management still need validation on Arch or CachyOS.

## Open release checks

- Full Windows extraction reported access denied on the ADB file-transfer PowerShell module on the test host. The candidate contains the verified source bytes and the existing copy could be read and exercised. Reproduce on a clean Windows host and check the cause before publishing. No system security setting was altered.
- Exercise Windows camera companion controls, OBS window capture, recording, the File Manager GUI, terminal launch, and use of the published dependency setup on a clean machine. Repeat USB and wireless scenarios on the Arch build.
- Build and verify Screen Fill Light with the approved signing identity or approve shipping the optional helper as source only. Confirm the license and publisher identity before making the repository public.
