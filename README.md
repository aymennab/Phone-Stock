# PhoneStock

PhoneStock is an Arabic-first, offline-first inventory app. Each phone keeps its own Drift/SQLite data and durable sync queue. A self-hosted FastAPI service on the shop laptop is the shared synchronization authority when it is available; the phones remain usable when it is off.

## Architecture and current status

- Flutter clients store inventory and queued operations locally. Sync starts after the active store is loaded, reacts to connectivity restoration, and retries about once per minute while the app is running; **More → Sync status** remains available for manual sync and conflict review. The server is not needed for local daily work.
- `backend/` contains the FastAPI API, SQLAlchemy models, Alembic setup, PostgreSQL Compose service, image storage, auth, and tests.
- The server provides versioned pull/push operations, idempotency, field-level merge/conflict records, and a unique sale-per-device constraint.
- Local operations are synchronized during a daily session. A locally recorded sale remains pending until the server accepts it.
- The mobile client currently uses HTTP. Use it only on a trusted shop LAN or an encrypted private VPN such as Tailscale/WireGuard. Do not port-forward the API or database. Production TLS and end-to-end installation validation remain incomplete.
- On first sync, the mobile client queues a one-time, non-destructive import of existing local devices, inspections, sales, reservations, expenses, and available image files. Existing local activity history is not bulk-imported. Back up each phone and review import conflicts before relying on the central copy.

See [IMPLEMENTATION_STATUS.md](IMPLEMENTATION_STATUS.md) for verified capabilities and remaining work.
The component and trust-boundary overview is in [ARCHITECTURE.md](ARCHITECTURE.md).
Mobile build and installation instructions are in [MOBILE_BUILDS.md](MOBILE_BUILDS.md), [ANDROID_BUILD_GUIDE.md](ANDROID_BUILD_GUIDE.md), and [IOS_BUILD_GUIDE.md](IOS_BUILD_GUIDE.md). GitHub Actions is configured to run Flutter checks, build Android debug/release APKs plus a release AAB on Ubuntu, and validate an unsigned iOS app on macOS. A signed App Store IPA is a separate manual job requiring Apple signing secrets. Backend tests have a separate Python workflow. CI artifacts remain unverified until the workflows run in the connected GitHub repository.

## Windows 11 setup

Install Docker Desktop with the WSL 2 backend. Copy the complete project folder to the Dell and double-click `Install-PhoneStock.bat`. It checks Windows 11 and Docker, creates `backend/.env` only when absent, generates random secrets, and starts the database and API. Save the one-time owner setup code printed on first install. Existing configuration and database volumes are not overwritten.

For a manual setup, from the project directory:

```powershell
Copy-Item backend/.env.example backend/.env
```

Edit `backend/.env`: set unique long random values for `POSTGRES_PASSWORD`, `TOKEN_SECRET`, and `BOOTSTRAP_CODE`. Keep this file private. Then initialize and start:

```powershell
docker compose --env-file backend/.env -f backend/docker-compose.yml up -d --build
```

The API container applies pending Alembic migrations on startup. Check `http://localhost:8000/health` or double-click `Check-PhoneStock.bat`; stop with `Stop-PhoneStock.bat`. Setup details are in [WINDOWS_SERVER_SETUP.md](WINDOWS_SERVER_SETUP.md), with common startup fixes in [WINDOWS_SERVER_TROUBLESHOOTING.md](WINDOWS_SERVER_TROUBLESHOOTING.md). Logs: `docker compose --env-file backend/.env -f backend/docker-compose.yml logs -f api`.

The first user registers with the one-time bootstrap code and becomes owner. The owner creates the store and issues an invitation for the second authorized user. Registration is closed to new users without a valid invitation after bootstrap.

## Local Wi-Fi setup

1. In the router, reserve a stable DHCP address for the laptop, or use its local DNS name.
2. In Windows Defender Firewall, allow TCP 8000 on the **Private** network profile only. Do not allow it on Public networks.
3. On each phone, open **More → Settings**, enter `http://<laptop-LAN-address>:8000`, and save. Sign in once while the server is reachable.
4. Use **More → Sync status** to upload and download. The laptop can then be shut down; pending phone operations remain local until the next session.

Changing Wi-Fi networks can change an unreserved address; update the configured address if needed. The health check indicates reachability, not successful synchronization.
Step-by-step connection details are in [NETWORK_CONNECTION_GUIDE.md](NETWORK_CONNECTION_GUIDE.md).

## Optional remote access

Install Tailscale or WireGuard on the laptop and both phones, then configure the app with the laptop's private VPN address. Restrict access to the two users/devices. Do not expose TCP 8000 or PostgreSQL (5432) on a public interface and do not configure router port forwarding. The service is plain HTTP at present, so remote use should be limited to a private VPN whose tunnel encrypts traffic.

## Backups and recovery

The API stores image files under the configured `IMAGE_ROOT`; PostgreSQL stores image metadata. On Windows use `Backup-PhoneStock.bat` and copy the resulting timestamped archive to an external disk. Archives include database, uploaded images, and secret-free server source/configuration; keep `backend/.env` separately in a password manager. [BACKUP_RESTORE.md](BACKUP_RESTORE.md) covers archive verification and restore tests. A restore drill still needs to run on the Dell; see also [BACKUP_AND_RESTORE.md](BACKUP_AND_RESTORE.md).

Laptop sleep, shutdown, power loss, or network loss pauses synchronization only. The mobile local database and operation queue remain available; synchronize again when the server returns. For safe PostgreSQL recovery after an unexpected power loss, let Docker restart the database normally and inspect its logs before resuming sync.

## Development and checks

Flutter:

```sh
flutter pub get
flutter analyze
flutter test
```

Backend (Python 3.11+):

```sh
python -m venv .venv
# Activate the environment, then:
pip install -r backend/requirements-dev.txt
cd backend
pytest
```

Backend tests use isolated SQLite. Alembic 0001–0004 upgrade/downgrade passed on temporary SQLite; live PostgreSQL, Windows firewall, VPN, two-phone Drift synchronization, and end-to-end image transfer remain unverified. See [SYNC_TEST_REPORT.md](SYNC_TEST_REPORT.md). `supabase/migrations` and `SUPABASE_SETUP.md` are historical only; the Flutter runtime no longer uses Supabase.

The current verification evidence and limitations are summarized in [TEST_REPORT.md](TEST_REPORT.md).
