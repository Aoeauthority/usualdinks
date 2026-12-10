#!/usr/bin/env bash
# Refusal cases for scripts/dev-preflight.sh that must stop BEFORE any connection is attempted.
# Uses fake refs and fake passwords only.
set -uo pipefail
cd "$(dirname "$0")/../.."
REF=abcdefghijklmnopqrst; OTHER=zyxwvutsrqponmlkjihg
PW=fake; PW+=pw     # assembled so no literal connection string with a password appears in the repo
GOOD="postgresql://postgres.$REF:$PW@aws-0-us-east-1.pooler.supabase.com:5432/postgres"
pass=0; fail=0
expect_refusal() { local id="$1" want="$2"; shift 2
  out="$(env -i PATH="$PATH" "$@" bash scripts/dev-preflight.sh deploy 2>&1)"; rc=$?
  if [[ $rc -ne 0 && "$out" == *"PREFLIGHT REFUSED"*"$want"* ]]; then echo "PASS $id refused: $want"; pass=$((pass+1));
  else echo "FAIL $id expected refusal containing '$want', got rc=$rc: $out"; fail=$((fail+1)); fi; }
expect_refusal P1 "not a 20-character" EXPECTED_REF="" TYPED_REF="" AUTHORIZED=true DB_URL="$GOOD"
expect_refusal P2 "typed project ref does not match" EXPECTED_REF=$REF TYPED_REF=$OTHER AUTHORIZED=true DB_URL="$GOOD"
expect_refusal P3 "not explicitly authorized" EXPECTED_REF=$REF TYPED_REF=$REF AUTHORIZED=false DB_URL="$GOOD"
expect_refusal P4 "user is not postgres.<expected ref>" EXPECTED_REF=$REF TYPED_REF=$REF AUTHORIZED=true DB_URL="postgresql://postgres.$OTHER:$PW@aws-0-us-east-1.pooler.supabase.com:5432/postgres"
expect_refusal P5 "user is not postgres.<expected ref>" EXPECTED_REF=$REF TYPED_REF=$REF AUTHORIZED=true DB_URL="postgresql://postgres:$PW@db.$REF.supabase.co:5432/postgres"
expect_refusal P6 "port is not 5432" EXPECTED_REF=$REF TYPED_REF=$REF AUTHORIZED=true DB_URL="postgresql://postgres.$REF:$PW@aws-0-us-east-1.pooler.supabase.com:6543/postgres"
expect_refusal P7 "not a Supabase pooler host" EXPECTED_REF=$REF TYPED_REF=$REF AUTHORIZED=true DB_URL="postgresql://postgres.$REF:$PW@evil.example.com:5432/postgres"
expect_refusal P8 "placeholder" EXPECTED_REF=$REF TYPED_REF=$REF AUTHORIZED=true DB_URL="postgresql://postgres.$REF:[YOUR-PASSWORD]@aws-0-us-east-1.pooler.supabase.com:5432/postgres"
expect_refusal P9 "SUPABASE_DEV_DB_URL is not configured" EXPECTED_REF=$REF TYPED_REF=$REF AUTHORIZED=true DB_URL=""
echo "PREFLIGHT REFUSALS: $pass passed, $fail failed"
[[ $fail -eq 0 ]]
