# Android build guide

Package ID: `com.phonestock.phonestock` (unchanged). Updating an installed copy also requires the new APK to be signed by the same certificate and to have a higher version code. Keep the existing APK and back up its local data before testing an update.

## Optional local setup on Windows

Local Android tooling is optional; the GitHub Actions workflow installs it on an Ubuntu runner. For local builds, install Flutter 3.50.3 and Android Studio, then use SDK Manager to install Android SDK Platform 36, Android SDK Build-Tools 36.0.0, Android SDK Platform-Tools, Android SDK Command-line Tools, and NDK 28.2.13676358 (Side by side). In PowerShell, from the project root:

```powershell
$env:ANDROID_SDK_ROOT = "$env:LOCALAPPDATA\Android\Sdk"
flutter config --android-sdk $env:ANDROID_SDK_ROOT
flutter doctor --android-licenses
flutter doctor -v
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

The debug APK is written to `build/app/outputs/flutter-apk/app-debug.apk`. Install it on a connected test phone with `adb install -r build/app/outputs/flutter-apk/app-debug.apk`. The first Gradle build downloads the pinned Android components and dependencies.

## Existing debug artifacts

`releases/android/PhoneStock-debug.apk` and `releases/android/PhoneStock-debug.aab` were built and checksum-verified in this workspace. Their hashes are in `releases/android/SHA256SUMS.txt`. The APK was signature-checked but was not installed on a physical phone here.

## Current test-release build status

The Android SDK path recorded in this workstation's `android/local.properties` is absent. A fresh build attempt stopped before compilation; the old files above were preserved and are not the current release. The GitHub workflow now installs Java 17, SDK Platform 36, Build-Tools 36.0.0, Platform-Tools, and NDK 28.2.13676358, then requests debug APK, release APK, and release AAB builds. Its artifact is named `phonestock-android-builds-<run number>` and contains build logs. This workflow has not yet been run against the connected GitHub repository, so these new outputs are not yet available.

## Release signing

For signed release outputs, configure all four repository Actions secrets: `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD`. Use the same keystore/certificate that signed the installed app if you need an in-place update. With no secrets, the release APK and AAB are unsigned; the debug APK uses a runner-generated debug key and may not update an existing installation. AABs are for Google Play upload and are not directly installable. Never commit the keystore or paste signing values into chat. Protect backups of the keystore and passwords outside the repository.

In GitHub, create each secret under **Settings → Secrets and variables → Actions → New repository secret**. For a keystore file on Windows, create the base64 value locally in PowerShell with `$bytes = [IO.File]::ReadAllBytes('C:\secure\phonestock-upload.jks'); [Convert]::ToBase64String($bytes)` and enter the result directly into GitHub Secrets. Do not add the base64 output to a repository file or issue.

Set the server address in the app's sign-in page or **More → Settings**. No shop-specific IP is embedded in the app. See [NETWORK_CONNECTION_GUIDE.md](NETWORK_CONNECTION_GUIDE.md).
