# Backup and restore

## Create and verify a backup

On Windows, keep the server running and run:

```powershell
backend\scripts\backup.ps1
```

The resulting `backend\data\backups\phonestock-YYYYMMDD-HHMMSS.zip` contains a PostgreSQL custom-format dump, a gzip tar of `/srv/data/images`, a ZIP containing secret-free backend source/migrations/deployment configuration, a manifest with SHA-256 hashes, and operator notes. The script writes a `.partial` archive first, checks ZIP CRCs, and renames it to `.zip` only after verification.

Copy each archive to a separate external drive or a second trusted computer. Keep `backend\.env` separately in a password manager or other protected secret store; the archive intentionally excludes credentials and the live `.env` file.

To verify the archive and restore it into a disposable PostgreSQL 17 container, without touching the live PhoneStock volumes:

```powershell
Restore-Test-PhoneStock.bat backend\data\backups\phonestock-YYYYMMDD-HHMMSS.zip
```

The test validates ZIP CRC and hashes, rejects unsafe image paths, starts a temporary container with a random name/password, restores the dump, queries `alembic_version`, then removes the temporary container. It does not publish a port or change the live database. It requires Docker Desktop and the `postgres:17-alpine` image.

## Manual production recovery

Only restore after confirming the archive and after making a separate current backup. Never test restore by overwriting the only production copy.

1. Start Docker Desktop, then run `Check-PhoneStock.bat` and confirm the services are healthy.
2. Create a fresh safety backup with `backend\scripts\backup.ps1`, then copy it off the laptop.
3. Run `Restore-Test-PhoneStock.bat` against the intended archive and require success.
4. Extract the verified archive to `C:\PhoneStock\restore`. Check the manifest hashes. Unpack `images.tar.gz` there with `tar -xzf C:\PhoneStock\restore\images.tar.gz -C C:\PhoneStock\restore`. Do not restore a partial archive.
5. Stop the API so no client writes occur: `docker compose --env-file backend/.env -f backend/docker-compose.yml stop api`.
6. Restore the database into the existing database volume. From PowerShell, use `cmd /c` for binary-safe stdin redirection after extracting `database.dump`:

```powershell
docker compose --env-file backend/.env -f backend/docker-compose.yml exec -T db dropdb -U phonestock phonestock
docker compose --env-file backend/.env -f backend/docker-compose.yml exec -T db createdb -U phonestock -O phonestock phonestock
cmd /c "docker compose --env-file backend/.env -f backend/docker-compose.yml exec -T db pg_restore --no-owner -U phonestock -d phonestock < C:\PhoneStock\restore\database.dump"
```

Replace `C:\PhoneStock\restore\database.dump` with the actual extracted file path. If `pg_restore` fails, stop here and restore the safety backup before restarting the API.

7. Confirm that the unpacked archive contains only the `images` directory. Copy it into the app data volume while the API is stopped. The old image directory is renamed and kept for rollback:

```powershell
$api = docker compose --env-file backend/.env -f backend/docker-compose.yml ps --all --quiet api
docker run --rm --volumes-from $api -v C:\PhoneStock\restore:/restore:ro alpine:3.20 sh -c 'if [ -d /srv/data/images ]; then mv /srv/data/images /srv/data/images.pre-restore; fi; cp -a /restore/images /srv/data/images'
docker compose --env-file backend/.env -f backend/docker-compose.yml start api
Check-PhoneStock.bat
```

The app will check/apply Alembic migrations on API startup. Confirm health and inspect API logs before synchronizing phones. Keep the old image directory until this check succeeds; do not delete the safety backup.

## Recovery limits

This workspace cannot run Docker because its `docker` command maps to Podman and the runtime directory is read-only. The isolated PostgreSQL restore script is implemented but has **not been executed here**. Run it on the Windows server and record the result before relying on backups. The manual production procedure above has not been exercised on the Dell; keep an independent copy of the existing database and images before using it.
