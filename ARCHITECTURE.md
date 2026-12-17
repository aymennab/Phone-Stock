# PhoneStock architecture

## Data flow

```text
Phone A: Drift/SQLite + image files + durable operation queue ─┐
                                                              ├─ HTTPS/private VPN or shop Wi-Fi ─ FastAPI ─ PostgreSQL
Phone B: Drift/SQLite + image files + durable operation queue ─┘                              └─ private image files
```

Each phone is a complete working copy for the supported local screens. A local repository commits its change and queues a sync operation; it does not wait for the laptop. The server can be powered off between synchronization sessions. When reachable, a phone uploads queued operations, then pulls device snapshots after its v2 cursor. Each changed-device snapshot includes typed current sales, reservations, expenses, images, and related activity rows for idempotent local upserts. Device versions and changed-field history allow independent field edits to merge and overlapping edits to become reviewable conflicts. Expense and sale corrections also carry optimistic versions. A unique server constraint and transaction ensure only one sale is accepted for a device.

## Trust boundaries

- PostgreSQL is reachable only from the API container. Compose publishes API port 8000 for the shop LAN.
- The API checks expiring signed access tokens, refresh token rotation, and store membership on protected routes. Passwords are PBKDF2 hashes; refresh tokens are stored as hashes.
- Local configuration secrets live in ignored `backend/.env`. Never put database credentials in the Flutter app.
- HTTP is currently supported for a trusted LAN. Remote access should use an encrypted private VPN and must not use router port forwarding. TLS and certificate provisioning are not configured in this release.

## Server startup

Docker Compose starts PostgreSQL and the API. The API container runs `alembic upgrade head` before Uvicorn. The migration `0001` creates the new central schema; it does not read or erase phone databases. Existing mobile app databases remain on each phone, but automatic bulk import of their preexisting records into PostgreSQL is not implemented.

## Sync scope and recovery

The protocol uses a durable local queue, operation IDs, stale-upload recovery, exponential retry delay, explicit conflict state, and incremental `DeviceChange` cursors. A one-time per-installation/store legacy pass queues existing local device/check, sale, reservation, expense, and image rows without deleting source rows; ambiguous legacy statuses are sent for server review. This importer and replays are not yet covered by a restart/two-phone integration test. Existing local activity rows are not bulk-imported; accepted new server operations create central audit events. Inspection data is synced as the existing device inspection list, not as an immutable per-component history.

Image files remain in app documents on each phone. New captures are copied there with picker-side quality reduction, queued with a stable operation ID and primary/order metadata, and uploaded idempotently. Server image metadata is private, and each pulled image is SHA-256 checked before saving. Image transfer has focused backend tests but no real two-client Flutter test yet.

The backup helper packages a PostgreSQL custom-format dump and an archive of image files with a manifest and hashes. `restore_test.py` validates the archive and restores into an isolated disposable PostgreSQL container. That script has not run in this restricted workspace. Store backups on a second physical device. Production restore is a documented operator procedure and has not been validated end to end. The phones remain operational during a server outage; queued writes persist locally for a later sync.
