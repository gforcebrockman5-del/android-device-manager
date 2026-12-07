# Camera Studio

Choose a saved device and open its rear or front camera. Select an available resolution and FPS. Use USB for higher-bitrate modes when practical. A requested mode can fail even when the camera advertises the size. Compare the preview and decoded dimensions or try a smaller mode.

The Windows camera companion offers controls for supported camera and preview operations, recording and reopening active sessions. The Linux Tk manager exposes camera settings and session controls with platform-specific differences. Torch, zoom, concurrent lenses and camera FPS depend on the device. Close the competing session if a second camera cannot start. Confirm any action that restarts the stream before going live.

In OBS, add a Window Capture source and select the titled scrcpy camera window. Keep the window available to OBS. For direct recording, choose the manager's record action and a writable destination. End the recording through the companion or manager to finalize the file. ADM's camera recording is video-only.

Screen Fill Light is an optional helper for front capture. Build and sign it using the Android source instructions, then install it on your own device. The button appears where supported by the companion. The helper displays a white window at high window brightness. Tap the white view to dismiss it. Existing installs require the original signing key for an in-place APK update.
