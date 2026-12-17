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
- CI is configured for a shared Flutter check, Ubuntu Android debug/release APK and release AAB builds, unsigned macOS iOS validation, and an optional manually dispatched signed App Store IPA job. This is source-level validation only; no GitHub Actions run completed.
- A separate Python 3.11 backend test workflow is configured with dependency caching and test-result/log artifacts; it also has not run remotely.
- Python AST parsing and backup config-bundle checks — passed. The generated 16-file in-memory server config bundle excluded the live `.env`.
- Windows distribution archive — ZIP CRC and required install/start/check/stop/backup/restore files verified; no live `.env` included. SHA-256: `95f86b9b15a6ee3240ce7aac728afea5b0db18d7261e09530401854b281ad902`.
- Full-project source archive — 176 tracked source/config files, CRC and required Flutter/backend/CI files verified; build caches, local databases, local Supabase state, MCP config, secrets, and release binaries excluded. Its SHA-256 is in the adjacent sidecar.
- VS Code Dart diagnostics for changed Flutter files — no errors reported. Flutter analyzer and tests above provide the stronger validation.

## Android build attempt

The requested fresh build was attempted with `flutter build apk --debug --build-name=1.0.0 --build-number=2`. It stopped before compilation because no Android SDK is installed. `adb` is also unavailable and no Android phone is connected. Therefore **no fresh APK or AAB was produced or staged**. The pre-existing files in `releases/android/` are older artifacts and are not represented as this test release.

The Android SDK path in `android/local.properties` points to a missing temporary SDK. Flutter 3.50.3 is available in this workstation's Flutter installation; its local path is intentionally omitted. The configured GitHub workflow installs Android SDK 36/NDK and is set to stage debug APK, release APK, and release AAB outputs when run successfully. Its artifact name is `phonestock-android-builds-<run number>`. No workflow run has yet produced these files.

## iOS build/signing status

An unsigned iOS build was attempted with `flutter build ios --release --no-codesign`, but this Linux Flutter installation does not expose the iOS build subcommand; no compilation began. `xcodebuild` and CocoaPods are also absent. The five Apple signing environment variables were absent; no IPA or macOS build logs exist. The workflow's unsigned job is compile validation only. A physical-device build requires a signed distribution path; TestFlight is documented as the recommended path.

## Not run / not verified

- The authenticated browser identifies the owner as `aymennab` and the existing public repository as `aymennab/Phone-Stock`. Its `main` branch contained only the initial README commit. A clean local branch, `copilot/phone-stock-ci`, is prepared with the project and CI workflows, based on `origin/main`; private data and local artifacts were excluded. The push attempt failed because this environment has no Git credential provider (`could not read Username for https://github.com`), so the branch is not yet on GitHub and Actions have not run. Connect GitHub Git operations through the official VS Code/GitHub authorization flow; do not send a password, token, certificate, or key in chat.
- CI Android outputs and macOS iOS outputs. The workflows are configured but have not run remotely.

- PostgreSQL 17 migrations, row locks, and concurrency. The local `docker` command is a Podman compatibility shim, not Windows Docker Desktop.
- PowerShell execution, Windows 11 installation/startup, Private firewall behavior, Dell LAN health, restart recovery, and a real backup/restore.
- Android installation on hardware; camera, gallery, QR, and Wi-Fi behavior on a physical phone.
- iOS compilation, signing, TestFlight processing, and iPhone installation.
- Two-phone inventory/image sync, offline restart/reconnect, sales/reservations, and human conflict-resolution scenarios.

No executed Flutter or backend test suite failed. Missing SDK/tooling and absent devices/credentials are blockers, not passing tests. See [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) for source-audit gaps and [releases/PhoneStock-Test-Release/Documentation/TEST_REPORT.md](releases/PhoneStock-Test-Release/Documentation/TEST_REPORT.md) for the Arabic handoff report.
