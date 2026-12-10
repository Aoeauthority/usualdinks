-- Rollback for 0300. DESTRUCTIVE: drops data created by that migration.
-- Take a backup first (see 09_DEPLOYMENT_AND_DNS_PLAN.md §Rollback). Run newest-first.
begin;
drop table if exists public.session_registrations, public.session_courts, public.play_sessions, public.divisions, public.seasons, public.courts, public.venues;
commit
