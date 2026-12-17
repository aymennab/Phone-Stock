# Implementation Status

Updated 2026-12-17. This is a development implementation with partial verification; it is not certified for production inventory or financial records.

## Implemented in the current workspace

- Flutter runtime is independent of Supabase. Each phone uses Drift/SQLite and app-document image files; the server is optional during ordinary use.
- Store memberships are cached per user and synchronized into the local Drift store/member tables so local device foreign keys have a parent record.
- Local create/edit/sale/reservation/expense/image operations are queued durably. The client recovers stale `uploading` rows, retries failed work with persisted exponential delay, uses a v2 incremental cursor, and stores a unique per-installation client ID.
- Existing local devices, inspections, sales, reservations, expenses, and image files are queued once for non-destructive import on first sync. Source rows remain on the phone. Existing audit activity is not bulk-imported.
- Local edits keep their optimistic version separate from the server-acknowledged device version. The server records each change's client ID so same-client offline edit chains can rebase, while overlapping changes from a different client become conflicts.
- Incremental device snapshots include typed sale, reservation, expense, image metadata, and related activity rows. Local application uses stable IDs/upserts and preserves pending local rows.
- Sales distinguish local pending, server confirmed, and conflicted states in the sales history. Server sales are transactional, and a unique constraint permits at most one sale per device.
- Expenses have a local detail-screen workflow, update the integer-centime aggregate, queue typed operations, and use optimistic row versions on the server.
- Image capture/gallery paths are copied to app documents with picker quality reduction. Upload uses stable operation IDs plus primary/order metadata; pull downloads are SHA-256 checked. Server validates common image signatures and private membership access.
- Conflict review supports device field changes and expense updates; sales and reservation state cannot be forced through ordinary device edits. Conflict resolutions create audit entries.
- In this update, sync now starts for the selected authenticated store, listens for connectivity restoration, and retries every 60 seconds while the app is running; the sync status screen shares that engine. QR lookup is scoped to the active store and supplies the signed-in user context. Sales history is store-scoped, and the financial-reports menu opens the existing data-backed dashboard.
- Server connection settings persist the last successful health check, and `/health` is accepted only when the response is HTTP 200 with JSON `status: ok`. iOS declares local-network access with an Arabic privacy description and a narrow local-network ATS allowance.
- The conflict screen only offers “apply local” where the backend supports that resolution (device updates/archives and expense updates); sales/reservation conflicts retain the explicit server-only choice.
- Alembic revisions 0001–0004 add expenses, image idempotency/order metadata, expense versions, and change-origin client IDs. The Drift upgrade path is additive through schema version 4.
- Windows batch wrappers, PowerShell server lifecycle scripts, Docker Compose log rotation, backup archive integrity/hash checks, a disposable restore test helper, and operator documentation are present.

## Verification performed

- `flutter pub get`: passed; Supabase is absent from Flutter dependency resolution.
- `flutter analyze`: passed with no issues.
- `flutter test`: **22 passed**, including expense persistence/queue behavior, pending sale labeling, and a simulated Drift v1-to-v4 upgrade that preserves a queued operation.
- Backend `pytest -q`: **9 passed** for auth/refresh, membership, idempotency, independent-field merge, conflicting/duplicate sales, typed related pull rows, image replay, expense versions/resolution, and a two-member same-client versus other-client conflict scenario.
- `python -m py_compile` passed for backend application, scripts, tests, and migrations.
- Alembic revisions 0001–0004 upgraded and downgraded against a temporary SQLite database. This is not PostgreSQL compatibility evidence.
- Android `flutter build apk --debug` and `flutter build appbundle --debug` passed using a temporary SDK. Verified outputs: `releases/android/PhoneStock-debug.apk` (197,508,778 bytes) and `releases/android/PhoneStock-debug.aab` (100,603,424 bytes); SHA-256 checksums are in `releases/android/SHA256SUMS.txt`. APK signature and package metadata were verified. The APK is debug-key signed and test-only; no production-signed release was built.
- Those Android binaries predate the current test-release attempt. The Android SDK configured on the current Linux host is missing; a new build stopped before compilation, and no new APK/AAB is included in `releases/PhoneStock-Test-Release/`.
- `.github/workflows/mobile-build.yml` now defines a shared Flutter check job, an Ubuntu job that installs Java 17/Android SDK 36/NDK and builds debug APK, release APK, and release AAB, and macOS jobs for unsigned iOS validation and optional signed App Store IPA export. `.github/workflows/backend-tests.yml` runs Python compilation and API tests when backend files change. Signing uses optional GitHub Secrets. These workflows have not run remotely; outputs are not yet verified.

## NOT VERIFIED / remaining limitations

### Incomplete functionality identified in the source audit

- English selection changes locale direction but most application screen labels remain Arabic-only; complete English localization is not implemented.
- Inspection data syncs as the current inspection list. Immutable, queryable inspection history and complete original/replaced/non-original/unknown/not-applicable workflows are not implemented end to end.
- Reservation editing/cancellation exists in repository/API logic but does not have a complete user-facing workflow. Detailed sales correction/archive history and report breakdowns by seller/date are also incomplete.
- Device-image replacement can leave old remote images orphaned; remote deletion/tombstones and end-to-end interrupted upload recovery are incomplete.
- Conflict review is not yet a structured side-by-side local/server comparison. The app limits “apply local” to operations supported by the server, but complete human review for every conflict type is not implemented.
- QR scanning is local-store scoped after this update, but archived/sold-specific scan guidance and a safe QR regeneration workflow remain incomplete.
- The dashboard is based on local Drift records and summarizes inventory/today/month sales; it is not a full server-backed reporting API and does not provide every requested financial/activity breakdown.

- PostgreSQL 17 migration/query/locking/concurrency tests were not run. The local `docker` command is a Podman compatibility shim, not Docker Desktop; its availability does not validate the Windows Compose setup or PostgreSQL behavior.
- The two-member test exercises real FastAPI ASGI endpoints, but does not use two Flutter Drift databases, turn off the server, restart phones, or verify a full offline/reconnect sequence.
- Flutter image upload/download across two phones, interrupted transfer, Android/iOS permissions, and local file corruption recovery are not end-to-end tested.
- Windows 11 batch/PowerShell syntax, Docker Desktop startup, Private firewall rules, DHCP reservation, VPN setup, and dual-boot operation were not executed in this Linux environment.
- Android installer compilation passed, but physical-device installation was not verified: no connected device was available and ADB daemon startup is blocked by the environment (`Operation not permitted`). Xcode/macOS and Apple signing credentials are unavailable, so iOS compilation and an installable IPA were not produced. CI builds and phone installation remain pending.
- The reviewed source and workflows are pushed to public branch `copilot/phone-stock-ci` in `aymennab/Phone-Stock`. Remote backend tests and Flutter analysis/tests passed. Two Android attempts failed during SDK setup (license acceptance and the retired `tools` package); fixes are pushed. Mobile run #5 is now compiling Android; unsigned iOS validation remains queued. No successful Android package or signed iOS IPA has been collected yet.
- Backup archive creation and the disposable PostgreSQL restore test are implemented but not executed. Production restore remains a documented operator procedure and is unverified.
- The one-time legacy importer is not covered by a real-data import report. Legacy activity rows are not imported; local files missing at import are skipped. Review every phone's local data and sync conflicts before relying on the server copy.
- Inspections are synchronized as the current device inspection list, not as immutable per-component inspection history. Archive/tombstone propagation is not fully verified.
- The client currently uses HTTP on LAN. Restrict access to trusted Wi-Fi or an encrypted private VPN; there is no TLS certificate provisioning. Login throttling is process-local, not persistent.
- Automatic sync is foreground/app-runtime only; mobile operating systems may pause timers while an app is suspended. The durable queue retries after the app is reopened, and a user can trigger sync from the status screen. Background execution guarantees are not implemented.

Do not describe PhoneStock as fully implemented until PostgreSQL, two-phone offline/restart, image transfer, Windows setup, and backup/restore acceptance scenarios pass. See [SYNC_TEST_REPORT.md](SYNC_TEST_REPORT.md) for exact evidence.
