-- Rollback for 0700. DESTRUCTIVE: drops data created by that migration.
-- Take a backup first (see 09_DEPLOYMENT_AND_DNS_PLAN.md §Rollback). Run newest-first.
begin;
drop view if exists public.v_head_to_head, public.v_partnership_stats, public.v_player_stats, public.v_season_standings, public.v_player_match_results;
drop function if exists private.stats_visible(uuid);
commit
