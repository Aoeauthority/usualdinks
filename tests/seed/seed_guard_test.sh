#!/usr/bin/env bash
# Seed safeguard tests: the guard must refuse every unsafe target, then seed a clean local DB.
# Usage: DB_URL=postgresql://postgres:postgres@127.0.0.1:54322/postgres tests/seed/seed_guard_test.sh
# Expects a freshly reset local database (no data, no environment marker).
set -uo pipefail
DB_URL="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54322/postgres}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
GUARD="$ROOT/supabase/seed/00_guard.sql"
fails=0; passes=0
refuse() {  # $1 label, $2 setup SQL, $3 target, $4 ref, $5 expected message fragment
  out=$(psql "$DB_URL" -q -X 2>&1 <<SQL
begin;
$2
select set_config('tud.seed_target', '$3', true), set_config('tud.expected_project_ref', '$4', true) \\g /dev/null
\\i $GUARD
rollback;
SQL
)
  if grep -q "seed refused: .*$5" <<<"$out"; then echo "PASS $1"; passes=$((passes+1));
  else echo "FAIL $1"; echo "$out" | tail -3; fails=$((fails+1)); fi
}
refuse "S1 no target declared"                  ""                                                                   ""            ""                     "target must be declared"
refuse "S2 unknown target 'production'"          "insert into private.environment (name) values ('local');"          "production"  ""                     "target must be declared"
refuse "S3 no environment marker"                ""                                                                   "local"       ""                     "no environment marker"
refuse "S4 database marked production"           "insert into private.environment (name, project_ref) values ('production', 'abcdefghijabcdefghij');" "development" "abcdefghijabcdefghij" "marked production"
refuse "S5 target/marker mismatch"               "insert into private.environment (name, project_ref) values ('development', 'abcdefghijabcdefghij');" "local" "" "does not match database marker"
refuse "S6 wrong project ref"                    "insert into private.environment (name, project_ref) values ('development', 'abcdefghijabcdefghij');" "development" "zzzzzzzzzzzzzzzzzzzz" "does not match database marker"
refuse "S7 ref not on allow-list"                "insert into private.environment (name, project_ref) values ('development', 'abcdefghijabcdefghij');" "development" "abcdefghijabcdefghij" "not on the development allow-list"
refuse "S8 real (non-test) account present"     "insert into private.environment (name) values ('local'); insert into auth.users (id, email) values (gen_random_uuid(), 'someone@gmail.com');" "local" "" "non-test accounts"
refuse "S9 league data already present"         "insert into private.environment (name) values ('local'); insert into public.leagues (slug, name, timezone) values ('real-club', 'Real Club', 'UTC');" "local" "" "already contains league data"
# S10 production marker is permanent
out=$(psql "$DB_URL" -q -X 2>&1 <<'SQL'
begin;
insert into private.environment (name, project_ref) values ('production', 'abcdefghijabcdefghij');
delete from private.environment;
rollback;
SQL
)
if grep -q "production environment marker is permanent" <<<"$out"; then echo "PASS S10 production marker cannot be removed"; passes=$((passes+1)); else echo "FAIL S10"; fails=$((fails+1)); fi
# S11 wrapper refuses a non-loopback host for 'local'
out=$(DB_URL="postgresql://postgres:x@db.example.supabase.co:5432/postgres" "$ROOT/scripts/seed-dev.sh" local 2>&1)
if grep -q "refused: local seed only targets" <<<"$out"; then echo "PASS S11 local wrapper refuses remote host"; passes=$((passes+1)); else echo "FAIL S11"; fails=$((fails+1)); fi
# S12 positive: seeds a clean local DB with the expected counts
"$ROOT/scripts/seed-dev.sh" local >/dev/null 2>&1
counts=$(psql "$DB_URL" -qAt -c "select (select count(*) from public.players p join public.league_members m on m.player_id = p.id where m.league_id = '00000000-0000-4000-c000-000000000001')
  || '/' || (select count(*) from public.play_sessions where league_id = '00000000-0000-4000-c000-000000000001')
  || '/' || (select count(*) from public.matches where league_id = '00000000-0000-4000-c000-000000000001' and status = 'final')
  || '/' || (select count(*) from public.leagues) || '/' || (select count(*) from auth.users where email not like '%@example.test')")
if [[ "$counts" == "9/4/18/2/0" ]]; then echo "PASS S12 local seed: 9 players, 4 sessions, 18 final matches, 2 leagues, 0 real accounts"; passes=$((passes+1));
else echo "FAIL S12 counts=$counts"; fails=$((fails+1)); fi
# S13 re-running is refused (no duplicate or partial data)
out=$("$ROOT/scripts/seed-dev.sh" local 2>&1)
if grep -q "already contains league data" <<<"$out"; then echo "PASS S13 second run refused, data unchanged"; passes=$((passes+1)); else echo "FAIL S13"; fails=$((fails+1)); fi
echo "SEED GUARD: $passes passed, $fails failed"
[[ $fails == 0 ]]
