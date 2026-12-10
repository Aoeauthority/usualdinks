#!/usr/bin/env bash
# Runs every backend test category against the local Supabase stack, the same way CI does.
# Each category is reported separately (see docs/BD-TUD-002/04_AUTOMATED_TEST_RESULTS.md).
#   SUPABASE="npx --yes supabase@3.6.0" scripts/test-local.sh      (stack must be running: supabase start)
set -uo pipefail
cd "$(dirname "$0")/.."
SB="${SUPABASE:-supabase}"
export DB_URL="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54322/postgres}"
eval "$($SB status -o env 2>/dev/null | grep -E '^(API_URL|PUBLISHABLE_KEY|ANON_KEY|SECRET_KEY|SERVICE_ROLE_KEY|JWT_SECRET|MAILPIT_URL)=')"
export API_URL PUBLISHABLE_KEY ANON_KEY SECRET_KEY SERVICE_ROLE_KEY JWT_SECRET MAILPIT_URL
OUT="${TEST_OUT:-test-results}"; mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
declare -A RESULT
run() { local name="$1"; shift; echo "::group::$name"; if "$@" > "$OUT/$name.log" 2>&1; then RESULT[$name]=PASS; else RESULT[$name]=FAIL; fi
        grep -E "PASS|FAIL|ERROR|passed|failed|COMPLETED|SUITE|Mismatch" "$OUT/$name.log" | tail -200; echo "::endgroup::"; }
reset() { $SB db reset >/dev/null 2>&1; }

reset
run sql_workflow_suite     psql "$DB_URL" -X -v ON_ERROR_STOP=1 -f tests/database/01_security_and_workflow.sql
run sql_hardening_suite    psql "$DB_URL" -X -v ON_ERROR_STOP=1 -f tests/database/02_hardening_multileague.sql
run concurrency_n7         env PSQL="psql $DB_URL" bash tests/concurrency/n7_registration_race.sh
run concurrency_n9         env PSQL="psql $DB_URL" bash tests/concurrency/n9_confirm_vs_dispute_race.sh
run api_authorization      node tests/api/api_authz.mjs --csv "$OUT/api_authorization.csv"
reset
run seed_guard             bash tests/seed/seed_guard_test.sh
if [[ -d tests/frontend-contract/node_modules ]]; then
  run frontend_contract_and_parity env PARITY_OUT="$OUT/parity.md" bash tests/frontend-contract/run.sh
fi
run advisors_security    $SB db advisors --type security --level info --fail-on info
run secret_scan_repo       python3 tests/secret-scan/scan_frontend.py contract tests supabase docs scripts .github
run readdy_prompts         python3 scripts/build-readdy-prompts.py --check
run source_control_backup bash tests/source-control/snapshot_test.sh
run rollback               env SUPABASE="$SB" bash tests/rollback/rollback_test.sh
# BD-TUD-003: rehearse the exact remote deployment verification sequence on a fresh local database.
run preflight_refusals     bash tests/remote/preflight_test.sh
reset
psql "$DB_URL" -qAtX -c "insert into private.environment (name) values ('local')" >/dev/null
run remote_rehearsal_preseed  env TEST_TARGET=local TEST_OUT="$OUT/rehearsal-pre" SUPABASE="$SB" bash scripts/remote-verify.sh pre-seed
bash scripts/seed-dev.sh local > "$OUT/rehearsal-seed.log" 2>&1 || echo "seed failed (see rehearsal-seed.log)"
run remote_rehearsal_postseed env TEST_TARGET=local TEST_OUT="$OUT/rehearsal-post" SUPABASE="$SB" bash scripts/remote-verify.sh post-seed
reset

echo; echo "== Summary =="
fail=0
for k in "${!RESULT[@]}"; do echo "${RESULT[$k]}  $k"; [[ ${RESULT[$k]} == FAIL ]] && fail=1; done | sort -k2
for k in "${!RESULT[@]}"; do [[ ${RESULT[$k]} == FAIL ]] && fail=1; done
exit $fail
