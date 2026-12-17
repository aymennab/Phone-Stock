# Windows 11 server setup

This server runs on the Dell Latitude 7320 when it is booted into Windows 11. The same laptop booted into Parrot OS cannot run this Windows setup at the same time.

## Install and initialize

1. Extract the **entire** server ZIP into a stable folder such as `C:\PhoneStock`. Keep this layout intact:

   ```text
   C:\PhoneStock\Start-PhoneStock.bat
   C:\PhoneStock\backend\scripts\start.ps1
   C:\PhoneStock\backend\docker-compose.yml
   ```

   Do not copy the `.bat` launcher by itself. It resolves the PowerShell script relative to its own location and reports the expected path if extraction is incomplete.
2. Install Docker Desktop for Windows and enable its WSL 2 backend. Start Docker Desktop and wait for **Engine running**. PostgreSQL runs in the private Compose container; do not install or publish a second PostgreSQL server for PhoneStock. Host Python is optional for server startup, but needed for backup and isolated restore-test helpers.
3. Double-click `Install-PhoneStock.bat`. It checks Windows 11, Docker/Compose and required files. If `backend\.env` does not exist, it generates unique random secrets and never overwrites an existing configuration. Save the one-time owner setup code printed by the installer; it is also stored in the private `backend\.env`. Do not send any server secret to the phones.
4. The installer uses the same path-safe startup script as `Start-PhoneStock.bat`. It starts PostgreSQL and the API, verifies the database connection, API container Python/dependencies, Alembic migration head, and `/health`, then prints IPv4 addresses. PostgreSQL is not published to the host network.
5. Double-click `Check-PhoneStock.bat` for container status, API/database health, and recent logs. Use `Stop-PhoneStock.bat` to stop services gracefully; it preserves Docker volumes. Use `Backup-PhoneStock.bat` to create a timestamped backup. Never use `docker compose down -v` unless intentionally deleting the central database and files.

Commands from the project folder:

```powershell
Start-PhoneStock.bat
Check-PhoneStock.bat
Stop-PhoneStock.bat
```

## Troubleshoot the missing `start.ps1` error

The launcher expects `backend\scripts\start.ps1` beside itself. If the error names a path such as `C:\Users\<you>\Pictures\backend\scripts\start.ps1`, the batch file is located in `Pictures`, but that folder does not contain the matching `backend` directory. This usually happens when only the `.bat` file was copied or when the ZIP's inner `PhoneStock-Server` folder was not opened.

In File Explorer, open the extracted folder that contains **both** `Start-PhoneStock.bat` and the `backend` folder, then run the launcher there. To check in PowerShell:

```powershell
Test-Path .\backend\scripts\start.ps1
Test-Path .\backend\docker-compose.yml
```

Both commands must return `True`. The launchers now display the missing path and extraction instructions when the layout is incomplete. They anchor script paths to the launcher's folder, so the current PowerShell working directory can be unrelated. To verify from another directory, substitute the actual extracted folder:

```powershell
$serverFolder = 'C:\PhoneStock'
Set-Location $env:TEMP
& "$serverFolder\Start-PhoneStock.bat"
```

The Compose logs use rotation (10 MB, three files). API logs: `docker compose --env-file backend/.env -f backend/docker-compose.yml logs -f api`; database logs: same command with `db`.

## PostgreSQL and migration administration

PostgreSQL is container-managed and bound to the Compose network. Port 5432 is not published on Windows. The backend applies migrations at startup. To inspect the current revision:

```powershell
docker compose --env-file backend/.env -f backend/docker-compose.yml exec db psql -U phonestock -d phonestock -c "select * from alembic_version;"
```

To check pending migration behavior in a development copy, use `docker compose ... exec api alembic current` and `docker compose ... exec api alembic history`. Do not edit production tables manually.

## LAN and firewall

1. Find the current laptop address with `Get-NetIPAddress -AddressFamily IPv4`; use the address on the shop Wi-Fi interface, not a loopback or `169.254.*` address.
2. Reserve that address for the laptop's Wi-Fi MAC address in the router's DHCP reservation page. If the address changes, update **More → Settings → Server address** on each phone.
3. Connect both phones to the same trusted Wi-Fi. Enter `http://<reserved-laptop-ip>:8000` in the app and save it.
4. In an elevated PowerShell window, add a Private-profile-only firewall rule:

```powershell
New-NetFirewallRule -DisplayName "PhoneStock API (Private LAN)" -Direction Inbound -Action Allow -Protocol TCP -LocalPort 8000 -Profile Private
```

Do not enable the rule for Public networks. Do not forward port 8000 on the router. The Compose configuration does not publish port 5432.

The app can use HTTP on the shop LAN, so only use it on a trusted network. For remote sync, install Tailscale or WireGuard on the laptop and phones and use the laptop's private VPN address. Keep the router closed. VPN access is optional; local Wi-Fi remains the fallback.

## Laptop availability and scheduled start

Phone data remains local while Windows is shut down, sleeping, disconnected, or booted into Parrot OS. Start Docker and PhoneStock for a sync session, then stop the containers before shutdown if convenient. Docker's restart policy recovers the services when Docker Desktop starts again.

To start on Windows sign-in, open **Task Scheduler → Create Basic Task**, choose **When I log on**, and set the action to `C:\PhoneStock\Start-PhoneStock.bat`. Use the real project path. Leave the task user-scoped; do not store a database password in the task arguments. If this machine is set to sleep, services pause until it wakes.

## Backups

Run `Backup-PhoneStock.bat` after the containers are healthy. The backup helper requires Python 3.10+ on the Windows host, in addition to Docker Desktop. It creates a timestamped archive under `backend\data\backups`, verifies ZIP integrity and stores hashes for the database, images, and secret-free application configuration. It deliberately excludes `backend\.env`; retain that separately in a password manager. Copy the archive to an external drive or another trusted computer. A copy only on the Dell does not protect against disk loss. See [BACKUP_RESTORE.md](BACKUP_RESTORE.md) for isolated restore verification. `Restore-Test-PhoneStock.bat` also uses host Python and Docker and restores into a new disposable PostgreSQL container, without connecting to the live Compose database.

Windows setup and firewall behavior have not been executed in this Linux workspace. Follow this procedure on the Dell and record its results before relying on it for production inventory.
