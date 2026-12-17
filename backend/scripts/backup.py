"""Create one byte-safe archive containing a PostgreSQL dump and image files."""

import argparse
import datetime as dt
import hashlib
import io
import json
import os
import subprocess
import zipfile
from pathlib import Path


def compose(project: Path, *args: str) -> bytes:
    command = [
        "docker", "compose", "--env-file", str(project / "backend/.env"),
        "-f", str(project / "backend/docker-compose.yml"),
        "--project-directory", str(project / "backend"), *args,
    ]
    return subprocess.run(command, check=True, stdout=subprocess.PIPE).stdout


def application_config(project: Path) -> bytes:
    """Bundle recoverable server code/configuration without the live .env."""
    backend = project / "backend"
    files = [
        backend / "Dockerfile",
        backend / "docker-compose.yml",
        backend / ".env.example",
        backend / "alembic.ini",
        backend / "requirements.txt",
        backend / "requirements-dev.txt",
    ]
    files.extend((backend / "app").rglob("*.py"))
    files.extend((backend / "alembic").rglob("*.py"))
    content = io.BytesIO()
    with zipfile.ZipFile(content, "w", compression=zipfile.ZIP_DEFLATED) as bundle:
        for path in sorted(set(files)):
            if path.is_file():
                bundle.write(path, path.relative_to(project).as_posix())
    return content.getvalue()


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--project-root", type=Path, required=True)
    project = parser.parse_args().project_root.resolve()
    output_dir = project / "backend/data/backups"
    output_dir.mkdir(parents=True, exist_ok=True)
    stamp = dt.datetime.now().astimezone().strftime("%Y%m%d-%H%M%S")
    target = output_dir / f"phonestock-{stamp}.zip"
    partial = target.with_suffix(".zip.partial")

    database = compose(
        project, "exec", "-T", "db", "pg_dump", "-Fc", "-U", "phonestock", "phonestock",
    )
    images = compose(
        project, "exec", "-T", "api", "sh", "-c",
        "mkdir -p /srv/data/images && tar -C /srv/data -czf - images",
    )
    config = application_config(project)
    manifest = {
        "format": 2,
        "created_at": dt.datetime.now(dt.timezone.utc).isoformat(),
        "database_dump": "PostgreSQL custom format",
        "included_configuration": "Secret-free backend source, migrations, and deployment configuration",
        "sha256": {
            "database.dump": hashlib.sha256(database).hexdigest(),
            "images.tar.gz": hashlib.sha256(images).hexdigest(),
            "application-config.zip": hashlib.sha256(config).hexdigest(),
        },
    }
    with zipfile.ZipFile(partial, "w", compression=zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("database.dump", database)
        archive.writestr("images.tar.gz", images)
        archive.writestr("application-config.zip", config)
        archive.writestr("manifest.json", json.dumps(manifest, indent=2))
        archive.writestr(
            "RESTORE.txt",
            "This archive includes database.dump, images.tar.gz, and secret-free application-config.zip. "
            "It intentionally excludes backend/.env and all credentials. Preserve the current backend/.env separately in a secure password manager. "
            "Stop the API. Restore database.dump using pg_restore -c -U phonestock -d phonestock. "
            "Extract images.tar.gz into the API data volume so /srv/data/images is restored. "
            "Restart the API and verify /health before allowing clients to sync.\n",
        )
    with zipfile.ZipFile(partial) as archive:
        corrupt = archive.testzip()
        if corrupt is not None:
            partial.unlink(missing_ok=True)
            raise RuntimeError(f"Backup archive verification failed at {corrupt}")
    os.replace(partial, target)
    print(f"Backup written: {target}")


if __name__ == "__main__":
    main()
