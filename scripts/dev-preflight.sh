#!/usr/bin/env bash
# Fail-closed checks that run before ANY remote development-database operation (BD-TUD-003).
#   scripts/dev-preflight.sh deploy|seed|verify
# Environment (provided by the GitHub "development" environment, never typed into chat):
#   DB_URL        session-pooler connection string for usual-dinks-dev (secret SUPABASE_DEV_DB_URL)
#   EXPECTED_REF  project ref of usual-dinks-dev (variable SUPABASE_DEV_PROJECT_REF)
#   TYPED_REF     ref typed by the person starting the workflow
#   AUTHORIZED    "true" only when the person ticked the authorization box for this run
# Prints only pass/fail lines; never prints the connection string or the password.
set -euo pipefail
MODE="${1:?usage: dev-preflight.sh deploy|seed|verify}"
fail() { echo "PREFLIGHT REFUSED: $*"; exit 1; }
ok() { echo "preflight ok: $*"; }

[[ "${EXPECTED_REF:-}" =~ ^[a-z0-9]{20}$ ]] || fail "SUPABASE_DEV_PROJECT_REF is missing or is not a 20-character project ref"
[[ "${TYPED_REF:-}" == "$EXPECTED_REF" ]] || fail "the typed project ref does not match the development environment"
[[ "${AUTHORIZED:-}" == "true" ]] || fail "the run was not explicitly authorized (tick the authorization box)"
[[ -n "${DB_URL:-}" ]] || fail "SUPABASE_DEV_DB_URL is not configured"
ok "typed ref matches the configured development project; run explicitly authorized"

# The connection string must be the Supabase SESSION pooler for exactly this project:
#   postgresql://postgres.<ref>:<password>@aws-<n>-<region>.pooler.supabase.com:5432/postgres
# (GitHub-hosted runners have no IPv6, so the direct db.<ref>.supabase.co host is unreachable; the
#  transaction pooler on 6543 cannot run migrations reliably.)
python3 - "$DB_URL" "$EXPECTED_REF" <<'PY' || exit 1
import sys, urllib.parse as u
url, ref = sys.argv[1], sys.argv[2]
def refuse(msg):
    print("PREFLIGHT REFUSED: " + msg); sys.exit(1)
if "[" in url or "YOUR-PASSWORD" in url: refuse("connection string still contains the [YOUR-PASSWORD] placeholder")
try:
    p = u.urlparse(url); port = p.port
except Exception:
    refuse("connection string could not be parsed (if the password has special characters, URL-encode it or reset it to letters and digits)")
if p.scheme not in ("postgres", "postgresql"): refuse("connection string is not a postgresql:// URL")
if p.username != f"postgres.{ref}": refuse("connection string user is not postgres.<expected ref> (copy the Session pooler string from the Connect panel)")
if not (p.hostname or "").endswith(".pooler.supabase.com"): refuse("connection string is not a Supabase pooler host (use Session pooler, not Direct connection)")
if port != 5432: refuse("connection string port is not 5432 (use Session pooler, not Transaction pooler on 6543)")
if (p.path or "").lstrip("/") != "postgres": refuse("connection string database is not 'postgres'")
if not p.password: refuse("connection string has no password (replace [YOUR-PASSWORD])")
print("preflight ok: session-pooler connection string for the expected project")
PY

q() { psql "$DB_URL" -X -qAt -v ON_ERROR_STOP=1 -c "$1"; }
q "select 1" >/dev/null 2>&1 || fail "cannot connect with SUPABASE_DEV_DB_URL (check the password and that the project is not paused)"
ok "connected"

# Only this application's tables may exist (a brand-new project has none). Anything else means the
# connection string points at some other project, so stop.
EXPECTED_TABLES="platform_admins audit_log players player_private player_preferences leagues league_admins league_members admin_invitations venues courts seasons divisions play_sessions session_courts session_registrations notifications teams team_members matches match_participants match_games score_submissions score_confirmations"
foreign="$(q "select coalesce(string_agg(c.relname, ','), '') from pg_class c join pg_namespace n on n.oid = c.relnamespace
              where n.nspname = 'public' and c.relkind in ('r','p','v','m') and c.relname <> all (string_to_array('$EXPECTED_TABLES v_player_match_results v_season_standings v_player_stats v_partnership_stats v_head_to_head', ' '))")"
[[ -z "$foreign" ]] || fail "public schema contains objects that are not part of The Usual Dinks: $foreign"
ok "public schema holds nothing but The Usual Dinks objects"

hist="$(q "select case when to_regclass('supabase_migrations.schema_migrations') is null then '' else (select coalesce(string_agg(version, ',' order by version), '') from supabase_migrations.schema_migrations) end")"
ours="$(ls supabase/migrations/*.sql | sed -E 's#.*/([0-9]+)_.*#\1#' | sort | paste -sd, -)"
[[ -z "$hist" || "$ours" == "$hist"* ]] || fail "migration history ($hist) is not a prefix of this repository's migrations"
ok "migration history is empty or a prefix of the repository's migrations"

# Apart from @example.test fixtures, the dev database may hold at most a few accounts that Shawn
# creates himself for the manual email checks (02_AUTHENTICATION_CONFIGURATION §5). Seeding needs zero.
# More than that means this is not the disposable dev database, so stop.
MAX_OWNER_ACCOUNTS=5
real_users="$(q "select count(*) from auth.users where email is null or email not like '%@example.test'")"
if [[ "$MODE" == "seed" ]]; then
  [[ "$real_users" == "0" ]] || fail "seeding needs a database with only @example.test accounts; found $real_users other account(s)"
else
  (( real_users <= MAX_OWNER_ACCOUNTS )) || fail "database has $real_users non-test accounts (more than the $MAX_OWNER_ACCOUNTS owner test accounts allowed in dev)"
fi
ok "no real player accounts ($real_users owner test account(s) besides @example.test fixtures)"

has_marker="$(q "select to_regclass('private.environment') is not null")"
marker=""
[[ "$has_marker" == "t" ]] && marker="$(q "select coalesce((select name || ':' || coalesce(project_ref, '') from private.environment), '')")"
[[ "$marker" != production:* ]] || fail "database is marked production"
case "$MODE" in
  deploy) [[ -z "$marker" || "$marker" == "development:$EXPECTED_REF" ]] || fail "database marker is '$marker'" ;;
  seed|verify) [[ "$marker" == "development:$EXPECTED_REF" ]] || fail "database marker is '${marker:-missing}', expected development:$EXPECTED_REF (run deploy-dev first)" ;;
  *) fail "unknown mode $MODE" ;;
esac
ok "environment marker: ${marker:-not yet created (first deployment)}"
echo "PREFLIGHT PASSED ($MODE) for $EXPECTED_REF"
