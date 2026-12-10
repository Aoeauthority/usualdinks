#!/usr/bin/env bash
# Verifies a deployed database through the real Auth + PostgREST interfaces (BD-TUD-003).
#
#   TEST_TARGET=development EXPECTED_REF=<ref> API_URL=https://<ref>.supabase.co PUBLISHABLE_KEY=<publishable key> \
#   DB_URL=<session-pooler URL from the protected environment> scripts/remote-verify.sh <phase>
#
#   TEST_TARGET=local scripts/remote-verify.sh <phase>     # rehearsal on the local stack (CI runs this)
#
# Phases (the deploy order is: migrate -> pre-seed -> seed -> post-seed):
#   pre-seed   schema verification, schema fingerprint, the two SQL suites (each rolls back), security advisor
#   post-seed  seed contents, API authorization + API concurrency, auth/exposure checks, statistics parity,
#              security and performance advisors
# Fails closed: any identity mismatch stops before a single test runs.
set -uo pipefail
PHASE="${1:?usage: remote-verify.sh pre-seed|post-seed}"
cd "$(dirname "$0")/.."
export TEST_TARGET="${TEST_TARGET:-local}"
SB="${SUPABASE:-supabase}"
OUT="${TEST_OUT:-test-results/remote-$TEST_TARGET}"; mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"

if [[ "$TEST_TARGET" == "local" ]]; then
  export DB_URL="${DB_URL:-postgresql://postgres:postgres@127.0.0.1:54322/postgres}"
  eval "$($SB status -o env 2>/dev/null | grep -E '^(API_URL|PUBLISHABLE_KEY|ANON_KEY|SECRET_KEY|SERVICE_ROLE_KEY|JWT_SECRET)=')"
  export API_URL PUBLISHABLE_KEY ANON_KEY SECRET_KEY SERVICE_ROLE_KEY JWT_SECRET
  ENV_NAME=local; EXPECTED_REF=""
elif [[ "$TEST_TARGET" == "development" ]]; then
  : "${EXPECTED_REF:?}" "${DB_URL:?}" "${API_URL:?}" "${PUBLISHABLE_KEY:?}"
  # Never use a service-role / secret key or the JWT secret against the hosted project.
  unset SECRET_KEY SERVICE_ROLE_KEY JWT_SECRET
  [[ "$EXPECTED_REF" =~ ^[a-z0-9]{20}$ ]] || { echo "refused: EXPECTED_REF is not a project ref"; exit 1; }
  [[ "$API_URL" == "https://$EXPECTED_REF.supabase.co" ]] || { echo "refused: API_URL is not https://$EXPECTED_REF.supabase.co"; exit 1; }
  [[ "$DB_URL" == *"$EXPECTED_REF"* ]] || { echo "refused: DB_URL does not name the expected project"; exit 1; }
  ENV_NAME=development
  export EXPECTED_REF
else
  echo "refused: TEST_TARGET must be local or development"; exit 1
fi
command -v psql >/dev/null || { echo "psql is required"; exit 1; }

marker="$(psql "$DB_URL" -qAtX -c "select name || ':' || coalesce(project_ref, '') from private.environment" 2>/dev/null || echo unreadable)"
[[ "$marker" == "$ENV_NAME:$EXPECTED_REF" ]] || { echo "refused: database marker is '$marker', expected '$ENV_NAME:$EXPECTED_REF'"; exit 1; }
echo "Target confirmed: $TEST_TARGET ${EXPECTED_REF:-(local)}; phase $PHASE"

declare -A RESULT
run() { local name="$1"; shift; echo "::group::$name"; if "$@" > "$OUT/$name.log" 2>&1; then RESULT[$name]=PASS; else RESULT[$name]=FAIL; fi
        grep -E "PASS|FAIL|NOT RUN|ERROR|passed|failed|Mismatch|No issues|^\+|^-" "$OUT/$name.log" | grep -v "^---\|^+++" | tail -250; echo "::endgroup::"; }
fingerprint() { scripts/schema-fingerprint.sh "$DB_URL" > "$OUT/schema.txt" && diff -u tests/remote/expected_schema.txt "$OUT/schema.txt" && echo "PASS schema identical to the CI-tested migrations (no differences)"; }

case "$PHASE" in
  pre-seed)
    run schema_verification   psql "$DB_URL" -X -qAt -v ON_ERROR_STOP=1 -v expected_env="$ENV_NAME" -v expected_ref="$EXPECTED_REF" -f tests/remote/schema_verification.sql
    run schema_fingerprint    fingerprint
    run sql_workflow_suite    psql "$DB_URL" -X -v ON_ERROR_STOP=1 -f tests/database/01_security_and_workflow.sql
    run sql_hardening_suite   psql "$DB_URL" -X -v ON_ERROR_STOP=1 -f tests/database/02_hardening_multileague.sql
    run advisors_security     $SB db advisors --remote="$DB_URL" --type security --level info --fail-on info
    ;;
  post-seed)
    run seed_contents         bash -c 'out=$(psql "$DB_URL" -X -qAt -v ON_ERROR_STOP=1 -f tests/remote/seed_contents.sql) || exit 1; echo "$out"; ! grep -q "^FAIL" <<<"$out"'
    run api_authorization     node tests/api/api_authz.mjs --csv "$OUT/api_authorization.csv"
    run auth_and_exposure     node tests/remote/exposure_checks.mjs
    if [[ -d tests/frontend-contract/node_modules ]]; then
      run statistics_parity   env PARITY_OUT="$OUT/parity.md" bash tests/frontend-contract/run.sh
    fi
    run advisors_security     $SB db advisors --remote="$DB_URL" --type security --level info --fail-on info
    run advisors_performance  $SB db advisors --remote="$DB_URL" --type performance --level info --fail-on error
    ;;
  *) echo "unknown phase $PHASE"; exit 1 ;;
esac

echo; echo "== Summary ($TEST_TARGET, $PHASE) =="
fail=0
for k in "${!RESULT[@]}"; do echo "${RESULT[$k]}  $k"; done | sort -k2
for k in "${!RESULT[@]}"; do [[ ${RESULT[$k]} == FAIL ]] && fail=1; done
exit $fail
