# Windows server troubleshooting

Use these checks on Windows 11 from the folder where the complete PhoneStock package was extracted. Keep the ZIP layout intact.

## The launcher says `start.ps1` does not exist

`Start-PhoneStock.bat` expects `backend\scripts\start.ps1` beside the `backend` folder. Do not copy a launcher by itself. In File Explorer, open the folder containing both `Start-PhoneStock.bat` and `backend`. Verify with PowerShell:

```powershell
Test-Path .\backend\scripts\start.ps1
Test-Path .\backend\docker-compose.yml
```

Both results must be `True`. The batch wrapper resolves paths relative to itself, so it can be launched from another current directory once the full folder is in place.

## Docker is unavailable

Open Docker Desktop and wait until it reports that the engine is running. In PowerShell:

```powershell
docker info
docker compose version
```

If either command fails, restart Docker Desktop and its WSL 2 backend, then retry `Start-PhoneStock.bat`. Host Python is not needed to start the server.

## First start / installer behavior

Prefer `Install-PhoneStock.bat`. It creates `backend\.env` with random secrets only when the file is absent, preserves any existing config, and shows the one-time bootstrap code on first install. Keep `.env` private and do not enter server secrets in either phone. `Start-PhoneStock.bat` intentionally does not replace or regenerate configuration. If only the template exists, configure it before starting.

## The startup script path does not exist

`Start-PhoneStock.bat` computes the backend script path from its own location (`%~dp0`), not the terminal's current directory. The expected file is `backend\scripts\start.ps1` beside the launcher. If the launcher is in `C:\Users\<you>\Pictures` without a sibling `backend` folder, the batch file stops with an extraction/layout error before invoking PowerShell. Extract the complete repository and launch the copy beside its `backend` folder. Do not copy the `.bat` file alone.

## Health check fails

Run `Check-PhoneStock.bat`, then inspect recent logs:

```powershell
docker compose --env-file backend/.env -f backend/docker-compose.yml logs --tail 100 api db
```

Confirm Docker has disk space and the images can be downloaded. The API health endpoint is `http://localhost:8000/health`; it checks the database connection. Do not delete the Docker volumes to troubleshoot: they contain the server database and image files.

## Phones cannot connect

On the Dell, run `Get-NetIPAddress -AddressFamily IPv4`. Use its active Wi-Fi address, excluding loopback and `169.254.*`. Connect the phone and Dell to the same trusted Wi-Fi. Allow inbound TCP 8000 on the Windows Private firewall profile only. Do not enable a Public profile rule or router port forwarding. In PhoneStock enter `http://<Dell-Wi-Fi-address>:8000` in the server field. See [NETWORK_CONNECTION_GUIDE.md](NETWORK_CONNECTION_GUIDE.md).

## Port 8000 is already in use

Find the owner before stopping anything:

```powershell
Get-NetTCPConnection -LocalPort 8000 -State Listen | Select-Object LocalAddress,LocalPort,OwningProcess
```

Do not stop an unknown process. If another application uses that port, arrange a planned port change in the Compose mapping and phone settings together.

## Stop and restart safely

Use `Stop-PhoneStock.bat`, which stops services while preserving volumes. Start later using `Start-PhoneStock.bat`. Do not run `docker compose down -v`; `-v` deletes the server's persistent database and files.

## Backup or restore problems

Backups require host Python 3.10+ and Docker Desktop. Run `Backup-PhoneStock.bat`; for a disposable archive restore check use `Restore-Test-PhoneStock.bat <archive.zip>`. See [BACKUP_AND_RESTORE.md](BACKUP_AND_RESTORE.md). Never test by overwriting the live database.

If a problem persists, keep the error text and the output of `Check-PhoneStock.bat`. Remove or redact credentials, tokens, email addresses, and customer details before sharing logs.
