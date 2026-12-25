#!/usr/bin/env bash
set -euo pipefail
task_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$task_root"
if [[ $# -ne 1 ]]; then
  echo 'Usage: scripts/backup.sh <new-output-file>' >&2
  exit 2
fi
mkdir -p "$(dirname "$1")"
# Refuse to overwrite an existing backup, even if pg_dump fails.
set -o noclobber
docker compose exec -T database pg_dump -U rebound -d rebound_v2 -Fc > "$1"
echo "Backup created: $1"
