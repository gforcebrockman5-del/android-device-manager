# Privacy and release audit

The source tree was assembled from a Windows and Linux allowlist. Personal V4.7, working configuration, original historical test reports and existing binaries were backed up privately. The public development history is a summary drawn from surviving files.

The candidate excludes saved registries, device IDs, LAN endpoints, usernames, home paths, ADB keys, signing material, logs and recordings. The published screenshot candidate shows an empty device selector. No physical device screen is visible. The icon is an original generated asset. Device model names in historical context describe hardware types and do not identify a unique unit.

The exact tracked files and package members were scanned for known private strings, private IP addresses, credential markers, and prohibited file types. The rebuilt Windows executable was checked for those strings in ASCII and UTF-16. The audit is a targeted inspection of the staged files. Dependencies sourced independently by users are outside its scope.

The regular Windows ZIP contains only ADM files. The Arch package declares its runtime dependencies. The Screen Fill Light APK and the old bundle containing third-party binaries are outside the release set. See the third-party notices and test report for remaining blockers.
