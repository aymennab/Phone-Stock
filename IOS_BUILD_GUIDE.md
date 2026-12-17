# iOS build guide

The iOS project uses bundle identifier `com.phonestock.phonestock`, display name PhoneStock, iOS deployment target 15.0, camera and photo library usage descriptions, and local-network ATS permission. Its Xcode project references Flutter's generated Swift Package Manager plugin package; there is no checked-in `ios/Podfile`, so CocoaPods is not currently the dependency manager for this checkout. The GitHub workflow resolves SPM dependencies and conditionally runs `pod install` if a Podfile is added later. iOS builds require macOS and Xcode; this Linux workspace cannot compile or sign the iOS target.

## Unsigned validation in GitHub Actions

The `PhoneStock mobile builds` workflow pins Flutter 3.50.3 and runs on code pushes, pull requests, or manual dispatch. The `ios-unsigned` job uses GitHub's `macos-26-intel` hosted runner because the locked `connectivity_plus` 7.3.2 dependency requires Xcode 26.1.1 or later; Intel is retained to avoid the prior arm64 runner capacity issue. The job records the Xcode version, resolves packages through SPM for this checkout (or installs CocoaPods if an `ios/Podfile` is added), validates the bundle ID and iOS 15.0 deployment target, and builds an unsigned device `.app`. Download `phonestock-ios-unsigned-validation-<run number>` from that workflow run. It validates compilation only; an unsigned `.app` is not installable on a physical iPhone. Dependency and build logs are included.

## Signed App Store IPA

The recommended real-device test path is TestFlight. The signed workflow exports an App Store Connect IPA, but does not automatically upload it; after a successful build, upload it to App Store Connect using Transporter or the App Store Connect upload flow, wait for processing, and add the iPhone as a TestFlight tester. This requires an active Apple Developer Program account and an App Store distribution certificate exported as a password-protected `.p12`, an App Store provisioning profile matching `com.phonestock.phonestock`, its exact profile name, and the Apple Team ID. Do not commit any signing asset.

In the GitHub repository, open **Settings → Secrets and variables → Actions → New repository secret** and add:

| Secret | Value |
|---|---|
| `APPLE_CERTIFICATE_BASE64` | Base64 contents of the `.p12` certificate file |
| `APPLE_CERTIFICATE_PASSWORD` | Password used to export the `.p12` |
| `APPLE_PROVISIONING_PROFILE_BASE64` | Base64 contents of the `.mobileprovision` file |
| `APPLE_TEAM_ID` | Apple Developer Team ID |
| `IOS_PROFILE_NAME` | Exact name of that App Store provisioning profile |

On macOS, create base64 values without line wrapping with `base64 -i signing.p12 | tr -d '\n'` and `base64 -i PhoneStock.mobileprovision | tr -d '\n'`. Paste their output directly into GitHub Secrets; never print them in CI logs or store them in the repository.

Run **Actions → PhoneStock mobile builds → Run workflow**, select the branch, set `signed_ios` to `true`, and start the run. Download `phonestock-ios-signed-ipa-<run number>` only after that job succeeds. The IPA is for App Store Connect distribution and still must be uploaded and pass Apple's processing before it can be installed through TestFlight. The workflow does not support Development or Ad Hoc profiles and does not upload to App Store Connect automatically. No GitHub workflow run or signed IPA has been verified from this workspace.

## Local Mac validation

On a Mac with Xcode installed, from the project root run:

```sh
flutter pub get
flutter analyze
flutter test
flutter build ios --release --no-codesign
```

This validates compilation but does not produce an installable IPA. Flutter resolves this project's plugins through Swift Package Manager; CocoaPods is only needed if the project later gains an `ios/Podfile`. To test camera, photo access, HTTP LAN access, and synchronization, install a properly signed build on an iPhone and use the server address described in [NETWORK_CONNECTION_GUIDE.md](NETWORK_CONNECTION_GUIDE.md).

The current configuration enables local networking narrowly through `NSAllowsLocalNetworking`; it does not globally allow arbitrary insecure HTTP loads. Validate the exact LAN deployment on actual iOS hardware before depending on it.
