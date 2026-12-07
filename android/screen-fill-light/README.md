# Screen Fill Light

Build using JDK 8 or JDK 17 with Java 8 target bytecode and Android SDK platform 32 with SDK build tools. Compile FillLightActivity.java against android.jar with javac -source 8 -target 8. Convert the compiled class files into classes.dex with d8 --lib pointing to android.jar. Link AndroidManifest.xml using aapt2 link with -I pointing to platform 32 android.jar. Add classes.dex at the APK ZIP root, run zipalign -f 4, then sign with apksigner sign --ks and your owner-controlled keystore. Verify with apksigner verify --verbose --print-certs before release.

Place the resulting Screen_Fill_Light.apk beside the Windows launcher or install it on the Android device using its package installer. Keep signing material private. The public candidate includes the helper source while a public signing identity and APK verification are pending.
