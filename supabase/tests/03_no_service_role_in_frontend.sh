#!/usr/bin/env bash
# N8: service-role / secret credentials are never present in frontend source or build output.
# Usage: ./03_no_service_role_in_frontend.sh <frontend-repo-dir>
# Run in CI on every PR to the frontend repo AND against the built out/ directory before deploy.
set -uo pipefail
DIR="${1:?frontend dir}"
TARGETS=()
for t in src public index.html out dist; do [[ -e "$DIR/$t" ]] && TARGETS+=("$DIR/$t"); done
# 1) Named secrets and Supabase secret-key formats
#    c2VydmljZV9yb2xl / InNlcnZpY2Vfcm9sZS = base64 of "service_role" as it appears inside a legacy JWT payload
PATTERN='service_role|SERVICE_ROLE|sb_secret_|c2VydmljZV9yb2xl|InNlcnZpY2Vfcm9sZS|SUPABASE_DB_PASSWORD|RESEND_API_KEY|re_[A-Za-z0-9]{8,}_[A-Za-z0-9]{8,}|TURNSTILE_SECRET|sk_live_|sk_test_'
HITS=$(grep -rInE "$PATTERN" "${TARGETS[@]}" 2>/dev/null | grep -v '\.map:' || true)
# 2) Committed env files (anything but .env.example)
ENVF=$(find "$DIR" -maxdepth 2 -name '.env*' ! -name '.env.example' -not -path '*/node_modules/*' 2>/dev/null || true)
if [[ -n "$HITS" || -n "$ENVF" ]]; then
  echo "N8 FAIL: possible secret material in frontend:"; [[ -n "$HITS" ]] && echo "$HITS" | cut -c1-200; [[ -n "$ENVF" ]] && echo "$ENVF"
  exit 1
fi
echo "N8 no service-role or secret credentials in frontend (${TARGETS[*]##*/}): PASS"
