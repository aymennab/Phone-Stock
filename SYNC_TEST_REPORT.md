# Synchronization test report

Date: 2026-12-14. These results describe tests run in the current Linux workspace; they are not a Windows or real-phone certification.

## Executed

| Scenario | Result | Evidence |
|---|---|---|
| Auth hash and refresh rotation | PASS | `backend/tests/test_server.py::test_auth_uses_password_hash_and_rotates_refresh_token` |
| Operation replay and independent device-field merge | PASS | `test_sync_is_idempotent_and_merges_independent_fields` |
| Duplicate sale accepted at most once | PASS | `test_server_accepts_only_one_sale_and_persists_conflict` |
| Membership authorization | PASS | `test_store_membership_is_required_for_private_sync` |
| Typed server pull includes sales, reservations, expenses, and activity | PASS | `test_pull_contains_sales_reservations_expenses_and_activity` |
| Image retry uses same stored row and publishes image snapshot | PASS | `test_image_upload_replay_is_idempotent_and_pulled` |
| Optimistic expense version conflict and manual apply-client resolution | PASS | `test_expense_versions_preserve_and_resolve_competing_edits` |
| Two authorized members edit independent fields and race offline-sale operations | PASS | `test_two_members_merge_independent_edits_and_only_confirm_one_offline_sale` |
| Flutter local expense line item, aggregate centimes and durable queue | PASS | `test/remaining_features_test.dart` |
| Flutter sale without actual price stays unknown; queued sale is shown as pending | PASS | `test/remaining_features_test.dart` |
| Flutter full suite and analyzer | PASS | `flutter analyze` had no issues; `flutter test` passed 22 tests |
| Alembic 0001–0004 fresh upgrade and downgrade on SQLite | PASS | Temporary `/tmp/phonestock-migration-v4.db`; no project data used |
| Same-client offline edit chain versus distinct-client overlap | PASS | `test_same_client_offline_edit_chain_rebases_but_other_client_conflicts` |
| Drift v1-to-v4 additive upgrade preserves queued work | PASS | `test/database_migration_test.dart` |

Backend command: `/tmp/phonestock-venv/bin/pytest -q` — **9 passed**.
Flutter: `flutter analyze` — no issues; `flutter test` — **22 passed**.

## Not verified

- PostgreSQL integration and concurrent transaction behavior: no PostgreSQL server was available. `psql` is installed, but PostgreSQL server binaries are absent. The `docker` command resolves to Podman and cannot create its runtime state under the restricted filesystem.
- Two actual Flutter Drift clients queued offline, restarted, reconnected, and exchanged changes. The two-member backend test exercises the real FastAPI ASGI application with separate member identities and client IDs, but it does not exercise Flutter SQLite queues or a real network outage.
- Device image upload/download from camera/gallery between separate Flutter clients. Backend verifies idempotency and image metadata; Flutter code checks SHA-256, but this path has no end-to-end test.
- Windows 11 startup, stop, firewall, router, Tailscale/WireGuard, or dual-boot behavior.
- Backup creation and disposable PostgreSQL restore script. This environment cannot run the required container runtime.
- Drift migration against a real copy of an older phone database. The test recreates the old affected columns in a temporary SQLite file; it is not a user phone backup.

## Required next verification

On a test copy of the Windows server, start a disposable PostgreSQL service, run Alembic 0001–0004 and the integration suite, create a backup, and run `Restore-Test-PhoneStock.bat` on that archive. On two test phones, seed independent local databases, turn off the server while creating changes and images, restart the server, synchronize both clients twice, and compare all records and sync states. Do not use production data for these tests.
