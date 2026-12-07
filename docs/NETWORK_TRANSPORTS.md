# Network transports

ADM keeps saved device settings on a physical profile. On USB, it learns a usable hardware serial from Android. It recognizes a wireless alias when its authorized ADB session reports the same identity. Device names, models and addresses alone never establish a match. Conflicting online identities are rejected. Existing Wi-Fi-only profiles without a verified hardware ID retain their manually configured endpoint until the owner can verify a match over USB.

If an older registry has two entries for the same phone, open the profile whose settings you want to keep and choose **Merge verified profiles**. Both USB and wireless must be online and report the same hardware ID. ADM saves a separate registry backup. It retains the selected profile's name, camera and peripheral settings. Other profile settings remain in the backup and are not combined automatically.

## Connect a phone hosting a hotspot

1. Join the phone's hotspot from the PC, plug in USB, and approve Android's USB debugging prompt.
2. Select the saved phone. On Windows use **T → Wireless Setup** or **6** on the device menu. On Linux open **Transport tools → Wireless setup**. **Connection Diagnostics** shows Android addresses that match an active PC interface's subnet. An interface such as `swlan0` can suggest an Android-hosted hotspot. The label is inferred and does not require a default gateway.
3. Prefer **paired Wireless Debugging**. Pair on the phone and PC first if needed. Use the connection port from the main Android Wireless Debugging screen, not the pairing port. ADM proposes a matching mDNS endpoint when it sees exactly one. Enter the known connection address if mDNS is unavailable.
4. If Android does not offer usable Wireless Debugging on that hotspot, choose **legacy TCP/IP**, select the matching address, and review the confirmation. Legacy ADB authorizes clients and does not encrypt transport. Use it on a trusted network. Switching adbd into TCP/IP mode can terminate active sessions.
5. Wait for ADM to verify matching hardware before unplugging USB. If the connection fails, keep USB in place, inspect diagnostics, and use **Switch legacy ADB back to USB** for the verified endpoint where possible. Manual disconnect closes the PC connection and can leave the Android port listening.

The candidate finder compares Android IPv4 and IPv6 addresses against active PC prefixes. It excludes loopback, link-local addresses and common cellular interfaces. Android interface labels, route filtering, VPN restrictions and hotspot isolation vary by device. An address in the same subnet is a candidate rather than proof of reachability. The diagnostics can explicitly probe a saved ADB port and export a summary without raw identifiers or addresses. No subnet-wide scanning is performed by this workflow.

## Preferences and recovery

Auto prefers USB for new operations, then a verified wireless transport. USB-only and Wi-Fi-only are available. Camera connection overrides still apply to new camera sessions, and adaptive quality uses the chosen transport. Existing camera sessions, recordings, File Manager jobs and Companion sessions remain bound to their original endpoint. If one drops, reconnect and start the operation again. A new Companion session requires a new code and explicit activation. Windows can make bounded standby reconnect attempts for saved hardware while refreshing the dashboard. Linux resolves on demand.

Windows retains the physical profile's recent raw telemetry in memory and recalibrates its current estimate when charging status or reported power source changes. Linux retains raw session telemetry keyed by profile. Neither writes the new telemetry history to disk.

## Terminal utilities

Use **Host ADB Terminal** for commands such as `adb devices -l`, `adb pair` and `adb connect`. On Windows, ADM adds its ADB directory to that terminal's environment and uses the selected device as the default when one is available. On Linux, the host terminal panel accepts common ADB connection commands. Its `-s` option targets a particular transport. Use **Android Device Shell** for commands such as `ip addr show`, `getprop` and `dumpsys battery`. Android runs the `adbd` service while the `adb` executable runs on the PC.
