#!/usr/bin/env bash
# N7: session capacity cannot be exceeded through concurrent registrations.
# LOCAL ONLY. Usage: PSQL="psql -h HOST -p PORT -U postgres -d DB" ./02_concurrent_capacity_test.sh
# Expects a freshly reset local Supabase DB (supabase db reset). 24 players race for 3 spots on one session.
set -euo pipefail
: "${PSQL:?set PSQL}"
N=24; CAP=3
$PSQL -q -v ON_ERROR_STOP=1 <<SQL >/dev/null
insert into auth.users (id, email, email_confirmed_at) select ('00000000-0000-0000-0001-' || lpad(g::text, 12, '0'))::uuid, 'race' || g || '@example.test', now() from generate_series(1, $N) g;
insert into public.leagues (id, slug, name, timezone) values ('00000000-0000-0000-0002-000000000001', 'race', 'Race League', 'America/New_York');
insert into public.players (id, user_id, display_name, slug)
  select ('00000000-0000-0000-0003-' || lpad(g::text, 12, '0'))::uuid, ('00000000-0000-0000-0001-' || lpad(g::text, 12, '0'))::uuid, 'Racer ' || g, 'racer-' || g from generate_series(1, $N) g;
insert into public.league_members (league_id, player_id) select '00000000-0000-0000-0002-000000000001', id from public.players where slug like 'racer-%';
insert into public.play_sessions (id, league_id, title, starts_at, ends_at, capacity, status)
  values ('00000000-0000-0000-0004-000000000001', '00000000-0000-0000-0002-000000000001', 'Race', now() + interval '1 day', now() + interval '1 day 2 hours', $CAP, 'scheduled');
SQL
START=$(date -u -d '+3 seconds' '+%Y-%m-%d %H:%M:%S.%N+00')
for g in $(seq 1 $N); do
  uid="00000000-0000-0000-0001-$(printf '%012d' $g)"
  $PSQL -q -t -v ON_ERROR_STOP=1 -c "select pg_sleep(greatest(0, extract(epoch from ('$START'::timestamptz - clock_timestamp()))));" \
        -c "set role authenticated; select set_config('request.jwt.claim.sub', '$uid', false);" \
        -c "select * from public.register_for_session('00000000-0000-0000-0004-000000000001');" >/dev/null &
done
wait
read REG WAIT DISTINCT MAXPOS <<<"$($PSQL -t -A -F' ' -c "select count(*) filter (where status='registered'), count(*) filter (where status='waitlisted'), count(distinct waitlist_position), max(waitlist_position) from public.session_registrations where session_id='00000000-0000-0000-0004-000000000001'")"
echo "registered=$REG waitlisted=$WAIT distinct_positions=$DISTINCT max_position=$MAXPOS"
if [[ "$REG" == "$CAP" && "$WAIT" == "$((N-CAP))" && "$DISTINCT" == "$((N-CAP))" && "$MAXPOS" == "$((N-CAP))" ]]; then
  echo "N7 concurrent registrations never exceed capacity, waitlist positions unique and gapless: PASS"
else
  echo "N7 FAIL"; exit 1
fi
