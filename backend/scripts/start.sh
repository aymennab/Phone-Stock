#!/usr/bin/env sh
set -eu
cd "$(dirname "$0")/.."
if [ ! -f .env ]; then cp .env.example .env; echo 'Edit backend/.env, then rerun.'; exit 1; fi
docker compose up -d --build
docker compose ps
