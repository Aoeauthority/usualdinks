#!/usr/bin/env bash
# Prints the application schema (public + private: functions with ACLs and source hashes, policies,
# relations with ACLs, columns, constraints, triggers, indexes, enums) one object per line, sorted.
# Extensions and default ACLs are left out because the hosted platform manages those itself.
#   scripts/schema-fingerprint.sh "$DB_URL" > out.txt
# tests/remote/expected_schema.txt is this output for a fresh local database at the current
# migrations. Regenerate it with:  scripts/schema-fingerprint.sh "$LOCAL_DB" > tests/remote/expected_schema.txt
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
psql "${1:?database URL}" -X -q -v ON_ERROR_STOP=1 -v detail=1 -f "$ROOT/tests/rollback/catalog_snapshot.sql" \
  | grep -vE '^(extensions|default_acl) \| ' | grep -v '^$' | LC_ALL=C sort
