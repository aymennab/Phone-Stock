"""Verify a PhoneStock backup in an isolated disposable PostgreSQL container."""

import argparse
import hashlib
import io
import json
import subprocess
import tarfile
import time
import uuid
import zipfile
from pathlib import Path, PurePosixPath


def run(args: list[str], *, input_bytes: bytes | None = None, check: bool = True):
    return subprocess.run(args, input=input_bytes, stdout=subprocess.PIPE,
                          stderr=subprocess.PIPE, check=check)


def validate_images(content: bytes) -> int:
    count = 0
    with tarfile.open(fileobj=io.BytesIO(content), mode="r:gz") as archive:
        for entry in archive.getmembers():
            path = PurePosixPath(entry.name)
            if path.is_absolute() or ".." in path.parts or path.parts[:1] != ("images",):
                raise ValueError(f"Unsafe image archive member: {entry.name}")
            if not (entry.isfile() or entry.isdir()):
                raise ValueError(f"Unsupported image archive entry: {entry.name}")
            count += int(entry.isfile())
    return count


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path, help="Timestamped PhoneStock .zip backup")
    args = parser.parse_args()

    with zipfile.ZipFile(args.archive) as archive:
        if archive.testzip() is not None:
            raise ValueError("ZIP integrity check failed")
        database = archive.read("database.dump")
        images = archive.read("images.tar.gz")
        manifest = json.loads(archive.read("manifest.json"))
        config = archive.read("application-config.zip") if "application-config.zip" in archive.namelist() else None
    for name, content in (("database.dump", database), ("images.tar.gz", images)):
        if hashlib.sha256(content).hexdigest() != manifest.get("sha256", {}).get(name):
            raise ValueError(f"SHA-256 verification failed for {name}")
    if config is not None and hashlib.sha256(config).hexdigest() != manifest.get("sha256", {}).get("application-config.zip"):
        raise ValueError("SHA-256 verification failed for application-config.zip")
    image_count = validate_images(images)

    name = f"phonestock-restore-check-{uuid.uuid4().hex[:12]}"
    password = uuid.uuid4().hex
    run([
        "docker", "run", "--detach", "--rm", "--name", name,
        "--env", "POSTGRES_USER=phonestock", "--env", f"POSTGRES_PASSWORD={password}",
        "--env", "POSTGRES_DB=phonestock", "postgres:17-alpine",
    ])
    try:
        deadline = time.monotonic() + 90
        while time.monotonic() < deadline:
            health = run(["docker", "exec", name, "pg_isready", "-U", "phonestock", "-d", "phonestock"], check=False)
            if health.returncode == 0:
                break
            time.sleep(2)
        else:
            raise TimeoutError("Disposable PostgreSQL container did not become ready")

        restored = run([
            "docker", "exec", "--interactive", name, "pg_restore",
            "--no-owner", "--clean", "--if-exists", "-U", "phonestock",
            "-d", "phonestock",
        ], input_bytes=database, check=False)
        if restored.returncode != 0:
            raise RuntimeError(restored.stderr.decode(errors="replace"))
        query = run([
            "docker", "exec", name, "psql", "-U", "phonestock", "-d", "phonestock",
            "-Atc", "SELECT count(*) FROM alembic_version",
        ])
        version_count = int(query.stdout.decode().strip())
        if version_count != 1:
            raise RuntimeError("Restored database does not contain one Alembic version row")
    finally:
        run(["docker", "rm", "--force", name], check=False)

    print(f"Verified backup integrity, restored PostgreSQL in disposable container, and inspected {image_count} image files.")


if __name__ == "__main__":
    main()
