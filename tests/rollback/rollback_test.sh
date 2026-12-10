#!/usr/bin/env bash
# Rollback + clean re-apply validation on the real local Supabase stack.
#   R1  catalog after 0001-0007            == catalog after 0001-0009 then 0009-down
#   R2  catalog after 0001-0009 (reset)    == catalog after 0009-down then re-applying 0009
#   R3  every down script, newest-first, removes all project objects (back to an empty project schema)
#   R4  re-applying 0001..0009 from files after R3 gives the same catalog as a clean reset
# Usage (repo root, local stack running): tests/rollback/rollback_test.sh   [SUPABASE=path/to/supabase]
set -euo pipefail
SB="${SUPABASE:-supabase}"
DB="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54322/postgres}"
snap() { psql "$DB" -q -X -f tests/rollback/catalog_snapshot.sql; }
apply() { psql "$DB" -q -X -v ON_ERROR_STOP=1 -f "$1" >/dev/null; }
fails=0
same() { if [[ "$2" == "$3" ]]; then echo "PASS $1"; else echo "FAIL $1"; diff <(echo "$2") <(echo "$3") || true; fails=$((fails+1)); fi; }
"$SB" db reset --version 20261210000700 >/dev/null 2>&1
PRE=$(snap)
"$SB" db reset >/dev/null 2>&1
FULL=$(snap)
apply supabase/rollback/20261210000900_down.sql
DOWN=$(snap)
same "R1 0009 rollback restores the exact 0001-0007 catalog" "$PRE" "$DOWN"
apply supabase/migrations/20261210000900_security_hardening.sql
same "R2 re-applying 0009 after rollback reproduces the clean-reset catalog" "$FULL" "$(snap)"
for f in $(ls supabase/rollback/*_down.sql | sort -r); do
  [[ "$f" == *000800* ]] && continue   # 0008 (ratings) is deferred and never applied
  apply "$f"
done
LEFT=$(psql "$DB" -qAtX -c "select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind in ('r','v')
  union all select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname in ('public','private') and p.oid not in (select objid from pg_depend where deptype='e')
  union all select count(*) from pg_namespace where nspname = 'private'" | tr '\n' ' ')
same "R3 all down scripts (newest-first) leave no tables, views, functions or private schema" "0 0 0 " "$LEFT"
for f in $(ls supabase/migrations/*.sql | sort); do apply "$f"; done
same "R4 re-applying every migration from files after full rollback matches a clean reset" "$FULL" "$(snap)"
echo "ROLLBACK: $((4 - fails)) passed, $fails failed"
[[ $fails == 0 ]]
