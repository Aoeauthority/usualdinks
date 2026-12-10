-- Rollback for 0400. DESTRUCTIVE: drops data created by that migration.
-- Take a backup first (see 09_DEPLOYMENT_AND_DNS_PLAN.md §Rollback). Run newest-first.
begin;
drop function if exists private.is_match_participant(uuid) cascade;
drop table if exists public.score_confirmations, public.score_submissions, public.match_games, public.match_participants, public.matches, public.team_members, public.teams;
commit
