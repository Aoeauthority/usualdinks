-- Rollback for 0200. DESTRUCTIVE: drops data created by that migration.
-- Take a backup first (see 09_DEPLOYMENT_AND_DNS_PLAN.md §Rollback). Run newest-first.
begin;
drop policy if exists platform_admins_self_read on public.platform_admins;
drop policy if exists audit_log_admin_read on public.audit_log;
revoke select on public.platform_admins, public.audit_log from authenticated;
alter table public.audit_log drop constraint if exists audit_log_league_fk;
drop trigger if exists players_set_owner on public.players;
drop function if exists private.players_set_owner();
drop table if exists public.admin_invitations, public.league_members, public.league_admins, public.leagues,
  public.player_preferences, public.player_private, public.players cascade;
drop function if exists private.admins_player(uuid);
drop function if exists private.can_view_league(uuid);
drop function if exists private.is_league_member(uuid);
drop function if exists private.is_league_admin(uuid, public.league_role);
drop function if exists private.current_player_id();
commit
