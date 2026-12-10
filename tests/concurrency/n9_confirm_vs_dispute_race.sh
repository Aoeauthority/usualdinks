#!/usr/bin/env bash
# N9: an opponent confirming and the other opponent disputing the same submission at the
# same instant never produce a mixed state. Exactly one response wins; the match ends either
# final (with official games) or disputed (without them).
# Usage: PSQL="psql postgresql://postgres:postgres@127.0.0.1:54322/postgres" ./n9_confirm_vs_dispute_race.sh
# Expects a freshly reset local Supabase DB. Creates its own league; ids do not collide with other suites.
set -euo pipefail
: "${PSQL:?set PSQL}"
K=10   # number of matches raced
U="00000000-0000-0000-0091-"; P="00000000-0000-0000-0092-"; L="00000000-0000-0000-0093-000000000001"
$PSQL -q -v ON_ERROR_STOP=1 <<SQL >/dev/null
insert into auth.users (id, email, email_confirmed_at) select ('${U}' || lpad(g::text, 12, '0'))::uuid, 'n9-' || g || '@example.test', now() from generate_series(1, 4) g;
insert into public.leagues (id, slug, name, timezone) values ('$L', 'n9-race', 'N9 Race', 'America/New_York');
insert into public.players (id, user_id, display_name, slug)
  select ('${P}' || lpad(g::text, 12, '0'))::uuid, ('${U}' || lpad(g::text, 12, '0'))::uuid, 'N9 ' || g, 'n9-' || g from generate_series(1, 4) g;
insert into public.league_members (league_id, player_id) select '$L', id from public.players where slug like 'n9-%';
insert into public.matches (id, league_id, format, status, scoring_rules)
  select ('00000000-0000-0000-0094-' || lpad(g::text, 12, '0'))::uuid, '$L', 'doubles', 'scheduled', '{"games_to_win":1,"points_to_win":11,"win_by":2,"max_points":null}'
  from generate_series(1, $K) g;
insert into public.match_participants (match_id, player_id, side)
  select m.id, ('${P}' || lpad(x.n::text, 12, '0'))::uuid, x.side from public.matches m
  cross join (values (1,1),(2,1),(3,2),(4,2)) x(n, side) where m.league_id = '$L';
SQL
# Player 1 submits a score for every match.
for g in $(seq 1 $K); do
  $PSQL -q -t -v ON_ERROR_STOP=1 -c "set role authenticated; select set_config('request.jwt.claim.sub', '${U}000000000001', false);" \
        -c "select public.submit_match_score('00000000-0000-0000-0094-$(printf '%012d' $g)', '[{\"s1\":11,\"s2\":6}]', gen_random_uuid());" >/dev/null
done
START=$(date -u -d '+3 seconds' '+%Y-%m-%d %H:%M:%S.%N+00')
for g in $(seq 1 $K); do
  m="00000000-0000-0000-0094-$(printf '%012d' $g)"
  for who in 3 4; do
    if [[ $who == 3 ]]; then call="select public.respond_to_score_submission((select id from public.score_submissions where match_id = '$m'), 'confirm')";
    else call="select public.respond_to_score_submission((select id from public.score_submissions where match_id = '$m'), 'dispute', 'It was 11-9')"; fi
    $PSQL -q -t -c "select pg_sleep(greatest(0, extract(epoch from ('$START'::timestamptz - clock_timestamp()))));" \
          -c "set role authenticated; select set_config('request.jwt.claim.sub', '${U}00000000000$who', false);" \
          -c "$call" >/dev/null 2>&1 &
  done
done
wait
read BAD FINAL DISPUTED <<<"$($PSQL -t -A -F' ' -c "
with s as (
  select m.id, m.status,
         (select count(*) from public.score_confirmations c join public.score_submissions ss on ss.id = c.submission_id where ss.match_id = m.id) as responses,
         (select count(*) from public.match_games g where g.match_id = m.id) as games,
         (select status from public.score_submissions ss where ss.match_id = m.id) as sub_status
  from public.matches m where m.league_id = '$L')
select count(*) filter (where responses <> 1
                          or not ((status = 'final' and games = 1 and sub_status = 'confirmed')
                               or (status = 'disputed' and games = 0 and sub_status = 'disputed'))),
       count(*) filter (where status = 'final'), count(*) filter (where status = 'disputed') from s")"
echo "inconsistent=$BAD final=$FINAL disputed=$DISPUTED (of $K)"
if [[ "$BAD" == "0" && $((FINAL + DISPUTED)) == "$K" ]]; then
  echo "N9 concurrent confirm vs dispute always yields exactly one consistent outcome: PASS"
else
  echo "N9 FAIL"; exit 1
fi
