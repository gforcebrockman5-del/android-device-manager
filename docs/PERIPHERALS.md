# ADM Companion preview

Install the optional APK on an Android 8.1 or newer device. ADM's existing ADB and scrcpy features work with the APK absent. The preview uses a separate package identifier because an in-place migration from the original Screen Fill Light would require its original signing key. Keep the original app if you want both. There is no automatic uninstall or transfer of app preferences.

1. In ADM, select a registered phone and open **Peripheral Manager**. On Windows, press **P** from the dashboard or device menu. The Windows package provides an app-local Python/Tk runtime. Arch uses its packaged Python and Tk.
2. Check the companion version, or select **Install APK…** and review the confirmation. On the PC, click **Start session**. Open the phone app if Android is locked and unlock normally.
3. Enter the 12-character code displayed by the PC. Select a mode on the phone. Check the PC name and active-mode indicator before sending input.
4. Use **Disconnect** on the phone or **Stop input** in the PC panel. **Esc** works while that panel has focus. On Windows, the panel shows **Ctrl+Alt+F12** if it acquired the global shortcut. If another panel or app owns that shortcut, use the visible Stop button in the relevant panel.

| Mode | Preview behavior |
|---|---|
| Fill Light | Full-screen white or colored light, brightness slider and warm-to-cool presets. Tap the illuminated screen to close it. Camera controls still open white Fill Light. Warm-to-cool presets are approximate. |
| Trackpad | Relative motion, taps, two-finger click and scrolling, tap-and-drag, button controls, sensitivity, optional acceleration and natural scrolling. |
| Numeric Keypad | Dedicated keypad codes on Windows and X11, arithmetic keys, backspace and Num Lock. |
| Macro Pad | Edit labeled key chords and short sequences as JSON on the PC. One preset per saved device. Import and export carry only the button definitions. |
| Drawing Tablet | Absolute pointer and click drag across the virtual desktop on Windows or the X11 screen. Pressure, tilt, hover, pen-specific injection and monitor selection are pending. |
| Stream Control | Sends configured hotkeys and asks for confirmation before each action. Confirm the actual stream state in OBS. Native OBS WebSocket control is pending. |
| Device Telemetry | Reports Android battery, charge, temperature, thermal status and free storage when available. The manager shows raw units in the field names. Existing ADM dashboard readings remain available. |

On Linux, input uses X11 XTEST. Install libxtst and use an X11 desktop session. Wayland devices can use non-input Companion features. Input requires a live, authorized ADB transport with reverse forwarding. For flaky wireless connections, stop and create a new session or connect over USB. Closing the phone activity or changing modes clears its active input state. Companion telemetry runs only in its selected mode. A live input session ends when the phone app leaves the foreground.
