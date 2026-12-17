# Mobile builds and installation

## Current environment

This checkout is on Linux. The Android SDK path in `android/local.properties` is currently missing, and this host has no Xcode. Android debug artifacts were built earlier with a temporary SDK; they are not builds from the latest CI changes. No local signed iOS IPA can be produced here.

The GitHub Actions workflow at `.github/workflows/mobile-build.yml` runs Flutter checks, builds an Android debug APK, release APK, and release AAB on Ubuntu, and builds an unsigned iOS device app on macOS. A separate manual job exports a signed App Store IPA when Apple secrets are configured. Android artifacts are retained for 30 days. The unsigned iOS `.app` is a validation output, not an installable IPA. Branch `copilot/phone-stock-ci` has been pushed to the public repository `aymennab/Phone-Stock`. Remote backend tests and Flutter analysis/tests passed; two Android attempts failed during SDK setup and the fixes are pushed. Run #5 is currently executing the Android Gradle build, while iOS validation is queued; no new APK/AAB or signed IPA is available yet.

Previously verified debug artifacts remain preserved in `releases/android/`: `PhoneStock-debug.apk` (197,508,778 bytes) and `PhoneStock-debug.aab` (100,603,424 bytes). Their checksums are in `releases/android/SHA256SUMS.txt`. The APK reports package `com.phonestock.phonestock`, version `1.0.0`, and is signed with a debug key; it has not been installed on a phone and is not the latest test-release build.

## Android local build

For optional local builds, install Flutter 3.50.3 and Android Studio with SDK Platform 36, Build-Tools 36.0.0, Platform-Tools, and NDK 28.2.13676358. Accept SDK licenses and configure `ANDROID_HOME` (or `ANDROID_SDK_ROOT`). The workflow installs these automatically on Ubuntu, so local Android SDK setup is not required for CI. Then run from the repository root:

```sh
flutter doctor -v
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
flutter build apk --release
flutter build appbundle --release
```

Debug outputs are `build/app/outputs/flutter-apk/app-debug.apk` and `build/app/outputs/bundle/debug/app-debug.aab`. Install a debug APK on a connected Android phone with `adb install -r build/app/outputs/flutter-apk/app-debug.apk`.

For local signed releases, create and protect an upload keystore outside source control, then configure `android/key.properties` (this file is ignored by Git). For GitHub builds, configure `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD` as repository Actions secrets. Use the same certificate that signed the installed app if you need an in-place update. Without these secrets, release APK/AAB outputs are unsigned and the runner debug APK has an ephemeral key; an APK update is only possible when its certificate matches the installed app and its version code is higher. An AAB is not directly installable.

```properties
storePassword=YOUR_STORE_PASSWORD
keyPassword=YOUR_KEY_PASSWORD
keyAlias=YOUR_KEY_ALIAS
storeFile=/absolute/path/to/phonestock-upload.jks
```

Build with `flutter build apk --release` and `flutter build appbundle --release`. Release signing is enabled only when this file exists. Keep at least two protected backups of the keystore and passwords; losing them can prevent future updates signed with the same identity. Do not use the debug key for distribution.

## iOS build

An iOS build requires macOS with Xcode. The GitHub workflow creates an **unsigned** device `.app` for compile validation and, in a separate manual job, a signed App Store IPA when a valid distribution certificate/profile are configured. To install on a real iPhone without owning a Mac, upload the signed IPA to App Store Connect and distribute it through TestFlight after Apple processing. Required GitHub Secrets and steps are in [IOS_BUILD_GUIDE.md](IOS_BUILD_GUIDE.md). Do not put certificates, provisioning profiles, or passwords in the repository or chat.

For local Mac validation, run `flutter pub get`, `flutter analyze`, `flutter test`, then `flutter build ios --release --no-codesign`. This command does not create an installable IPA.

## Artifact checksums

After creating a release artifact, calculate SHA-256 before sharing it:

```sh
sha256sum build/app/outputs/flutter-apk/app-debug.apk
sha256sum build/app/outputs/bundle/debug/app-debug.aab
```

Only report paths, sizes, checksums, and device-install results for artifacts that actually exist and were checked.
