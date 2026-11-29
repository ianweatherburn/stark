#!/usr/bin/env bash
# Updates and (re)starts Stark with Docker Compose, stamping the build with its number, commit and
# time so the About page shows exactly what is running.
#
#   scripts/deploy.sh            pull the latest code, rebuild and restart
#   scripts/deploy.sh --no-pull  rebuild and restart the code you already have
#
# Run it from anywhere; it works in the repository folder that contains it.
set -euo pipefail

cd "$(dirname "$0")/.."

if [[ "${1:-}" != "--no-pull" ]]; then
  git pull --ff-only
fi

if [[ ! -f docker-compose.yml ]]; then
  echo "No docker-compose.yml here. Copy docker-compose.example.yml to docker-compose.yml first (see docs/DEPLOY.md)." >&2
  exit 1
fi

# The build number is the number of commits, so it goes up with every change pushed to git.
STARK_BUILD_NUMBER="$(git rev-list --count HEAD)"
STARK_COMMIT="$(git rev-parse --short HEAD)"
if [[ -n "$(git status --porcelain --untracked-files=no)" ]]; then
  STARK_COMMIT="${STARK_COMMIT}-modified"
fi
STARK_BUILD_DATE="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
export STARK_BUILD_NUMBER STARK_COMMIT STARK_BUILD_DATE

echo "Building Stark $(cat VERSION) build ${STARK_BUILD_NUMBER} (${STARK_COMMIT})"
docker compose build
docker compose up -d
docker compose logs --tail 15 stark
