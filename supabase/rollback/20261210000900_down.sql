-- Rollback for 0900 (security hardening). Restores the 0001-0007 definitions exactly.
-- DESTRUCTIVE: deletes member invitations (they cannot exist without 0009) and the
-- environment marker. Take a backup first. Run newest-first. Verified by
-- tests/rollback/rollback_test.sh (catalog snapshot before 0009 == after this rollback).
begin;
-- 9. covering indexes
drop index if exists public.matches_court_id_fk_idx;
drop index if exists public.matches_division_id_fk_idx;
drop index if exists public.play_sessions_venue_id_fk_idx;
drop index if exists public.play_sessions_division_id_fk_idx;
drop index if exists public.session_courts_court_id_fk_idx;
drop index if exists public.teams_division_id_fk_idx;
drop index if exists public.match_participants_team_id_fk_idx;
drop index if exists public.score_submissions_submitted_by_player_fk_idx;
drop index if exists public.score_confirmations_player_id_fk_idx;
-- 8. environment marker
drop table if exists private.environment;
drop function if exists private.environment_guard();
-- 6. audit TRUNCATE guard
drop trigger if exists audit_log_no_truncate on public.audit_log;
-- 4/5. invitation-based membership
drop function if exists public.accept_invitation(text);
drop function if exists public.revoke_invitation(uuid);
drop function if exists public.create_member_invitation(uuid, text);
delete from public.admin_invitations where invite_type = 'member';
alter table public.admin_invitations drop constraint if exists admin_invitations_role_matches_type;
alter table public.admin_invitations alter column role set not null;
alter table public.admin_invitations drop column if exists invite_type;
alter table public.leagues drop column if exists self_join_enabled;
alter table public.leagues alter column visibility set default 'public';
-- 3. cross-league isolation
drop trigger if exists play_sessions_block_direct_cancel on public.play_sessions;
drop function if exists private.block_direct_cancel();
drop trigger if exists play_sessions_same_league on public.play_sessions;
drop trigger if exists matches_same_league on public.matches;
drop trigger if exists session_courts_same_league on public.session_courts;
drop trigger if exists teams_same_league on public.teams;
drop trigger if exists team_members_same_league on public.team_members;
drop function if exists private.enforce_same_league();
revoke update on public.venues, public.seasons, public.divisions, public.play_sessions, public.courts, public.teams from authenticated;
grant update on public.venues, public.seasons, public.divisions, public.play_sessions, public.courts, public.teams to authenticated;
drop policy if exists session_registrations_read on public.session_registrations;
create policy session_registrations_read on public.session_registrations for select to anon, authenticated
  using (exists (select 1 from public.play_sessions s where s.id = session_id and private.can_view_league(s.league_id)));
drop policy if exists players_public_read on public.players;
create policy players_public_read on public.players for select to anon, authenticated
  using (status = 'active' and is_directory_visible);
-- 1. email verification
drop policy if exists players_verified_insert on public.players;
drop policy if exists players_verified_update on public.players;
drop policy if exists players_verified_delete on public.players;
drop policy if exists player_private_verified_insert on public.player_private;
drop policy if exists player_private_verified_update on public.player_private;
drop policy if exists player_private_verified_delete on public.player_private;
drop policy if exists player_preferences_verified_insert on public.player_preferences;
drop policy if exists player_preferences_verified_update on public.player_preferences;
drop policy if exists player_preferences_verified_delete on public.player_preferences;
drop policy if exists leagues_verified_insert on public.leagues;
drop policy if exists leagues_verified_update on public.leagues;
drop policy if exists leagues_verified_delete on public.leagues;
drop policy if exists venues_verified_insert on public.venues;
drop policy if exists venues_verified_update on public.venues;
drop policy if exists venues_verified_delete on public.venues;
drop policy if exists courts_verified_insert on public.courts;
drop policy if exists courts_verified_update on public.courts;
drop policy if exists courts_verified_delete on public.courts;
drop policy if exists seasons_verified_insert on public.seasons;
drop policy if exists seasons_verified_update on public.seasons;
drop policy if exists seasons_verified_delete on public.seasons;
drop policy if exists divisions_verified_insert on public.divisions;
drop policy if exists divisions_verified_update on public.divisions;
drop policy if exists divisions_verified_delete on public.divisions;
drop policy if exists play_sessions_verified_insert on public.play_sessions;
drop policy if exists play_sessions_verified_update on public.play_sessions;
drop policy if exists play_sessions_verified_delete on public.play_sessions;
drop policy if exists session_courts_verified_insert on public.session_courts;
drop policy if exists session_courts_verified_update on public.session_courts;
drop policy if exists session_courts_verified_delete on public.session_courts;
drop policy if exists teams_verified_insert on public.teams;
drop policy if exists teams_verified_update on public.teams;
drop policy if exists teams_verified_delete on public.teams;
drop policy if exists team_members_verified_insert on public.team_members;
drop policy if exists team_members_verified_update on public.team_members;
drop policy if exists team_members_verified_delete on public.team_members;
drop policy if exists notifications_verified_insert on public.notifications;
drop policy if exists notifications_verified_update on public.notifications;
drop policy if exists notifications_verified_delete on public.notifications;
drop function if exists private.is_verified();
-- 2 + restored RPC/helper definitions from 0002/0006
create or replace function private.players_set_owner()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  -- admin_create_player sets tud.placeholder_insert for admin-created placeholders.
  if (select auth.uid()) is not null and not private.is_platform_admin()
     and coalesce(current_setting('tud.placeholder_insert', true), '') <> 'on' then
    new.user_id := (select auth.uid());
    new.status := 'active';
  end if;
  new.created_by := coalesce(new.created_by, (select auth.uid()));
  return new;
end $$;

create or replace function private.require_uid()
returns uuid language plpgsql stable set search_path = '' as $$
declare v uuid := (select auth.uid());
begin
  if v is null then raise exception 'authentication required' using errcode = '28000'; end if;
  return v;
end $$;


create or replace function public.join_league(p_league_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.require_uid(); v_player uuid := private.current_player_id();
begin
  if v_player is null then raise exception 'complete your player profile first' using errcode = 'P0001'; end if;
  if not exists (select 1 from public.leagues where id = p_league_id and status = 'active' and visibility = 'public') then
    raise exception 'league not open for self-join' using errcode = '42501';
  end if;
  insert into public.league_members (league_id, player_id) values (p_league_id, v_player)
  on conflict (league_id, player_id) do update set status = 'active'
    where public.league_members.status = 'inactive';  -- 'archived' (removed by admin) stays removed
end $$;


create or replace function public.admin_set_league_member(p_league_id uuid, p_player_id uuid, p_status public.record_status, p_reason text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_before jsonb;
begin
  perform private.require_uid();
  if not private.is_league_admin(p_league_id, 'admin') then raise exception 'league admin required' using errcode = '42501'; end if;
  select to_jsonb(lm) into v_before from public.league_members lm where league_id = p_league_id and player_id = p_player_id;
  insert into public.league_members (league_id, player_id, status) values (p_league_id, p_player_id, p_status)
  on conflict (league_id, player_id) do update set status = excluded.status;
  perform private.write_audit('league_member.set_status', 'player', p_player_id, p_league_id, p_reason, v_before,
    jsonb_build_object('status', p_status));
end $$;


create or replace function public.admin_create_player(p_league_id uuid, p_display_name text, p_slug text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  perform private.require_uid();
  if not private.is_league_admin(p_league_id, 'admin') then raise exception 'league admin required' using errcode = '42501'; end if;
  perform set_config('tud.placeholder_insert', 'on', true);   -- tells players_set_owner not to claim the row
  insert into public.players (display_name, slug, user_id, created_by) values (p_display_name, p_slug, null, (select auth.uid()))
  returning id into v_id;
  perform set_config('tud.placeholder_insert', '', true);
  insert into public.league_members (league_id, player_id) values (p_league_id, v_id);
  perform private.write_audit('player.admin_create', 'player', v_id, p_league_id, null, null,
    jsonb_build_object('display_name', p_display_name));
  return v_id;
end $$;


create or replace function public.create_admin_invitation(p_league_id uuid, p_email text, p_role public.league_role)
returns text language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.require_uid(); v_token text; v_id uuid;
begin
  if not private.is_league_admin(p_league_id, 'owner') then raise exception 'league owner required' using errcode = '42501'; end if;
  if p_role = 'owner' then raise exception 'owner role cannot be invited' using errcode = '22023'; end if;
  if p_email !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'invalid email' using errcode = '22023'; end if;
  perform private.enforce_rate_limit('create_admin_invitation', 20, interval '1 day');
  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  insert into public.admin_invitations (league_id, email, role, token_hash, invited_by)
  values (p_league_id, p_email, p_role, extensions.digest(v_token, 'sha256'), v_uid) returning id into v_id;
  perform private.write_audit('invitation.create', 'admin_invitation', v_id, p_league_id, null, null,
    jsonb_build_object('email', p_email, 'role', p_role));
  return v_token;
end $$;


create or replace function public.accept_admin_invitation(p_token text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.require_uid(); v_inv public.admin_invitations; v_email text;
begin
  perform private.enforce_rate_limit('accept_admin_invitation', 10, interval '1 hour');
  select * into v_inv from public.admin_invitations
   where token_hash = extensions.digest(p_token, 'sha256') and accepted_at is null and revoked_at is null and expires_at > now()
   for update;
  if not found then raise exception 'invitation invalid or expired' using errcode = '42501'; end if;
  select email into v_email from auth.users where id = v_uid;
  if lower(v_email) <> lower(v_inv.email::text) then
    raise exception 'invitation was issued to a different email address' using errcode = '42501';
  end if;
  insert into public.league_admins (league_id, user_id, role, granted_by)
  values (v_inv.league_id, v_uid, v_inv.role, v_inv.invited_by)
  on conflict (league_id, user_id) do update set role = excluded.role;
  update public.admin_invitations set accepted_by = v_uid, accepted_at = now() where id = v_inv.id;
  perform private.write_audit('invitation.accept', 'admin_invitation', v_inv.id, v_inv.league_id, null, null,
    jsonb_build_object('role', v_inv.role));
  return v_inv.league_id;
end $$;


create or replace function public.get_my_profile()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'player', to_jsonb(p) - 'created_by',
    'private', to_jsonb(pp) - 'player_id',
    'preferences', to_jsonb(pr) - 'player_id',
    'is_platform_admin', private.is_platform_admin(),
    'league_roles', coalesce((select jsonb_agg(jsonb_build_object('league_id', la.league_id, 'role', la.role))
                              from public.league_admins la where la.user_id = (select auth.uid())), '[]'::jsonb))
  from (select 1) one
  left join public.players p on p.user_id = (select auth.uid())
  left join public.player_private pp on pp.player_id = p.id
  left join public.player_preferences pr on pr.player_id = p.id
  where (select auth.uid()) is not null;
$$;


-- 7. pg_graphql: not re-created automatically. Re-enable in Dashboard > Database > Extensions if wanted.
commit;
