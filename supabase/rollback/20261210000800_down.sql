-- Rollback for 0800. DESTRUCTIVE: drops data created by that migration.
-- Take a backup first (see 09_DEPLOYMENT_AND_DNS_PLAN.md §Rollback). Run newest-first.
begin;
drop table if exists public.rating_history, public.player_ratings;
commit
