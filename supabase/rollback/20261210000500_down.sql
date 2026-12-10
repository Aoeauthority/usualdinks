-- Rollback for 0500. DESTRUCTIVE: drops data created by that migration.
-- Take a backup first (see 09_DEPLOYMENT_AND_DNS_PLAN.md §Rollback). Run newest-first.
begin;
drop function if exists private.notify(uuid, text, text, text, text, jsonb, text);
drop table if exists public.notifications;
commit
