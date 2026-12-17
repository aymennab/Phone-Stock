#!/usr/bin/env sh
set -eu
cd "$(dirname "$0")/.."
docker compose ps
docker compose logs --tail 80 api db
curl --fail --silent http://localhost:8000/health || true
