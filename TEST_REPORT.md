# PhoneStock verification report

Updated 17 December 2026. This report separates this session's commands from earlier checked-in artifacts. It does not claim a complete device acceptance test.

## Passed in this session

- Flutter 3.50.3 `pub get` — passed.
- Flutter `analyze` — no issues found.
- Flutter `test` — **22 tests passed**.
- Backend API tests — **9 passed** using isolated SQLite/FastAPI fixtures. Coverage includes authentication/refresh, membership, idempotency, merges/conflicts, duplicate-sale prevention, related sync rows, image replay, expense versions, and multi-member operations.
- Alembic `upgrade head`, `downgrade base`, `upgrade head`, then `current` on a newly created temporary SQLite database — passed at revision 0004 (head). This is not PostgreSQL validation.
- iOS `Info.plist` parsed successfully; local-network usage text and the narrow `NSAllowsLocalNetworking` ATS setting are present.
- GitHub Actions workflow YAML parsed and every `bash`/`sh` run block passed `bash -n`.
- GitHub Actions: Flutter analysis and all 22 tests passed in mobile runs 1 and 5. Earlier Android attempts failed during SDK setup (license acceptance, then the retired `tools` package) before compilation, producing no APK/AAB. Fixes are pushed: disable the oversized Flutter SDK cache, accept licenses, request only `platform-tools` from setup-android, and supersede stale runs. Run #5 is now executing the Android Gradle build; its iOS validation job remains queued. No mobile package has succeeded yet.
- GitHub Actions backend workflow run 1 passed in 20 seconds and uploaded `phonestock-backend-tests-1` (test-result/log artifact).
- Python AST parsing and backup config-bundle checks — passed. The generated 16-file in-memory server config bundle excluded the live `.env`.
- Windows distribution archive — ZIP CRC and required install/start/check/stop/backup/restore files verified; no live `.env` included. SHA-256: `95f86b9b15a6ee3240ce7aac728afea5b0db18d7261e09530401854b281ad902`.
- Full-project source archive — 176 tracked source/config files, CRC and required Flutter/backend/CI files verified; build caches, local databases, local Supabase state, MCP config, secrets, and release binaries excluded. Its SHA-256 is in the adjacent sidecar.
- VS Code Dart diagnostics for changed Flutter files — no errors reported. Flutter analyzer and tests above provide the stronger validation.

## Android build attempt

The requested fresh build was attempted with `flutter build apk --debug --build-name=1.0.0 --build-number=2`. It stopped before compilation because no Android SDK is installed. `adb` is also unavailable and no Android phone is connected. Therefore **no fresh APK or AAB was produced or staged**. The pre-existing files in `releases/android/` are older artifacts and are not represented as this test release.

The Android SDK path in `android/local.properties` points to a missing temporary SDK. Flutter 3.50.3 is available in this workstation's Flutter installation; its local path is intentionally omitted. The first two remote Android attempts stopped in setup before compilation. The corrected workflow installs Android SDK 36/NDK and stages debug APK, release APK, and release AAB as `phonestock-android-builds-<run number>`; run #5 has entered the Android Gradle build but has not produced these files yet.

## iOS build/signing status

An unsigned iOS build was attempted with `flutter build ios --release --no-codesign`, but this Linux Flutter installation does not expose the iOS build subcommand; no local compilation began. `xcodebuild` and CocoaPods are also absent. No Apple signing secrets were configured and no IPA exists. Run #5's unsigned macOS job remains queued; it is compile validation only. A physical-device build requires a signed distribution path; TestFlight is documented as the recommended path.

## Not run / not verified

- The public repository `aymennab/Phone-Stock` now has the pushed branch `copilot/phone-stock-ci`; the source is publicly visible. Remote backend tests and Flutter analysis/tests passed. The first two Android setup attempts failed before compilation; run #5 is now compiling Android, with its iOS job queued. No successful Android package, signed iOS IPA, or physical-device install has been verified yet.

- PostgreSQL 17 migrations, row locks, and concurrency. The local `docker` command is a Podman compatibility shim, not Windows Docker Desktop.
- PowerShell execution, Windows 11 installation/startup, Private firewall behavior, Dell LAN health, restart recovery, and a real backup/restore.
- Android installation on hardware; camera, gallery, QR, and Wi-Fi behavior on a physical phone.
- iOS compilation, signing, TestFlight processing, and iPhone installation.
- Two-phone inventory/image sync, offline restart/reconnect, sales/reservations, and human conflict-resolution scenarios.

No Flutter or backend test suite failed locally or remotely; the initial Android workflow setup failed before compilation and is not counted as a passing build. Missing local SDK/tooling and absent devices remain blockers. See [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) for source-audit gaps and [releases/PhoneStock-Test-Release/Documentation/TEST_REPORT.md](releases/PhoneStock-Test-Release/Documentation/TEST_REPORT.md) for the Arabic handoff report.
