#!/usr/bin/env bash
# Seed the Usual Dinks DEVELOPMENT dataset (fictional only).
#   scripts/seed-dev.sh local                 # local Supabase (supabase start)
#   scripts/seed-dev.sh development <ref>     # remote dev project; DB URL from SUPABASE_DEV_DB_URL
# The SQL guard (supabase/seed/00_guard.sql) is the real safeguard; this wrapper adds host checks.
set -euo pipefail
TARGET="${1:?usage: seed-dev.sh local|development [project-ref]}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
case "$TARGET" in
  local)
    DB_URL="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54322/postgres}"
    HOST="$(python3 -c 'import sys,urllib.parse as u; print(u.urlparse(sys.argv[1]).hostname)' "$DB_URL")"
    [[ "$HOST" == "127.0.0.1" || "$HOST" == "localhost" ]] || { echo "refused: local seed only targets 127.0.0.1/localhost (got $HOST)"; exit 1; }
    # Mark a local database once (only ever done here, only for loopback hosts).
    psql "$DB_URL" -qAt -v ON_ERROR_STOP=1 -c "insert into private.environment (name) values ('local') on conflict (singleton) do nothing" >/dev/null
    REF=""
    ;;
  development)
    REF="${2:?project ref required for development}"
    DB_URL="${SUPABASE_DEV_DB_URL:?set SUPABASE_DEV_DB_URL (from the protected environment, never typed into chat)}"
    [[ "$DB_URL" == *"$REF"* ]] || { echo "refused: DB URL does not reference project $REF"; exit 1; }
    ;;
  *) echo "refused: unknown target $TARGET"; exit 1 ;;
esac
psql "$DB_URL" -q -v ON_ERROR_STOP=1 -v seed_target="$TARGET" -v expected_project_ref="$REF" -f "$ROOT/supabase/seed/run_dev_seed.sql"
