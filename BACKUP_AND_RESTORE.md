# Backup and restore

The supported backup procedure, archive format, isolated restore test, manual recovery steps, and recovery limitations are documented in [BACKUP_RESTORE.md](BACKUP_RESTORE.md). In short, run `backend\scripts\backup.ps1` on Windows and store a copy away from the Dell. Run `Restore-Test-PhoneStock.bat <backup.zip>` to test an archive in an isolated disposable PostgreSQL container before relying on it.

Backup and restore scripts are implemented, but a real Windows backup and restore drill has not been run in this workspace. Preserve the live Docker volumes and make a separate current backup before any production restore.
