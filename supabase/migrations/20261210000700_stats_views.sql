-- =============================================================================
-- The Usual Dinks · Migration 0007 · Derived statistics (computed, not stored)
-- Status: PROPOSED FOR REVIEW (BD-TUD-001). Not applied anywhere.
-- Rollback: rollback/20261210000700_down.sql
-- =============================================================================
-- All views use security_invoker = true so the caller's RLS applies: anon only
-- ever sees final matches from public leagues. Nothing here is stored, so a
-- score correction is reflected everywhere instantly with no recalculation job.
-- If volume ever makes these slow (unlikely below ~50k matches), swap the
-- standings view for a table refreshed inside apply_final_score.
-- =============================================================================
begin;

create or replace function private.stats_visible(p_player_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce((select pr.show_stats_publicly from public.player_preferences pr where pr.player_id = p_player_id), true)
      or p_player_id = private.current_player_id()
      or private.admins_player(p_player_id);
$$;
revoke all on function private.stats_visible(uuid) from public;
grant execute on function private.stats_visible(uuid) to anon, authenticated;
grant execute on function private.current_player_id() to anon;   -- returns null for anon
grant execute on function private.admins_player(uuid) to anon;   -- returns false for anon

-- One row per player per final match.
create view public.v_player_match_results with (security_invoker = true) as
select
  m.id as match_id, m.league_id, m.season_id, m.division_id, m.session_id, m.format, m.finalized_at,
  mp.player_id, mp.side,
  (m.winner_side = mp.side) as won,
  coalesce(sum(case when mp.side = 1 then g.side1_points else g.side2_points end), 0)::int as points_for,
  coalesce(sum(case when mp.side = 1 then g.side2_points else g.side1_points end), 0)::int as points_against,
  count(*) filter (where (mp.side = 1 and g.side1_points > g.side2_points) or (mp.side = 2 and g.side2_points > g.side1_points))::int as games_won,
  count(*) filter (where (mp.side = 1 and g.side1_points < g.side2_points) or (mp.side = 2 and g.side2_points < g.side1_points))::int as games_lost
from public.matches m
join public.match_participants mp on mp.match_id = m.id
left join public.match_games g on g.match_id = m.id
where m.status = 'final' and m.counts_for_standings
group by m.id, mp.player_id, mp.side;

-- Season standings. Mirrors src/lib/stats.ts computeStandings() from Prompt 001A
-- so server and browser agree: eligible (played >= leagues.standings_min_games)
-- first, then win % desc, then average point differential desc, then played desc.
-- Ranks are only assigned to eligible players (others = "NR").
create view public.v_season_standings with (security_invoker = true) as
with agg as (
  select
    r.league_id, r.season_id, r.division_id, r.player_id,
    count(*)::int as played,
    count(*) filter (where r.won)::int as wins,
    count(*) filter (where not r.won)::int as losses,
    round(count(*) filter (where r.won)::numeric / nullif(count(*), 0), 4) as win_pct,
    sum(r.points_for)::int as points_for,
    sum(r.points_against)::int as points_against,
    (sum(r.points_for) - sum(r.points_against))::int as point_diff,
    round((sum(r.points_for) - sum(r.points_against))::numeric / nullif(count(*), 0), 2) as avg_diff
  from public.v_player_match_results r
  where r.season_id is not null
  group by r.league_id, r.season_id, r.division_id, r.player_id
), flagged as (
  select a.*, (a.played >= l.standings_min_games) as eligible
  from agg a join public.leagues l on l.id = a.league_id
)
select f.season_id, f.division_id, f.player_id, f.played, f.wins, f.losses, f.win_pct,
       f.points_for, f.points_against, f.point_diff, f.avg_diff, f.eligible,
       -- Exact ties (same win %, avg diff and played) now SHARE a rank (fixes a 001A limitation;
       -- computeStandings() must be updated to match). Ranks may skip after a tie (1,2,2,4).
       case when f.eligible then rank() over (
              partition by f.season_id, f.division_id, f.eligible
              order by f.win_pct desc, f.avg_diff desc, f.played desc) end as rank
from flagged f;

-- Career totals per format (respects the player's show_stats_publicly preference).
create view public.v_player_stats with (security_invoker = true) as
select
  r.player_id, r.format,
  count(*)::int as played,
  count(*) filter (where r.won)::int as wins,
  count(*) filter (where not r.won)::int as losses,
  round(count(*) filter (where r.won)::numeric / nullif(count(*), 0), 4) as win_pct,
  sum(r.games_won)::int as games_won, sum(r.games_lost)::int as games_lost,
  sum(r.points_for)::int as points_for, sum(r.points_against)::int as points_against,
  max(r.finalized_at) as last_played_at
from public.v_player_match_results r
where private.stats_visible(r.player_id)
group by r.player_id, r.format;

-- Doubles partnerships, derived (no partnerships table to keep in sync).
create view public.v_partnership_stats with (security_invoker = true) as
select a.player_id, b.player_id as partner_id,
       count(*)::int as played, count(*) filter (where a.won)::int as wins,
       count(*) filter (where not a.won)::int as losses,
       (sum(a.points_for) - sum(a.points_against))::int as point_diff,
       max(a.finalized_at) as last_played_at
from public.v_player_match_results a
join public.v_player_match_results b on b.match_id = a.match_id and b.side = a.side and b.player_id <> a.player_id
where a.format = 'doubles' and private.stats_visible(a.player_id)
group by a.player_id, b.player_id;

-- Head-to-head: matches where the two players were on opposite sides.
create view public.v_head_to_head with (security_invoker = true) as
select a.player_id, b.player_id as opponent_id,
       count(distinct a.match_id)::int as played,
       count(distinct a.match_id) filter (where a.won)::int as wins,
       count(distinct a.match_id) filter (where not a.won)::int as losses,
       max(a.finalized_at) as last_played_at
from public.v_player_match_results a
join public.v_player_match_results b on b.match_id = a.match_id and b.side <> a.side
where private.stats_visible(a.player_id)
group by a.player_id, b.player_id;

grant select on public.v_player_match_results, public.v_season_standings, public.v_player_stats,
                public.v_partnership_stats, public.v_head_to_head to anon, authenticated;

commit;
