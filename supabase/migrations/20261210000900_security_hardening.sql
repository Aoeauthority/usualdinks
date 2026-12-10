-- =============================================================================
-- The Usual Dinks · Migration 0009 · Security hardening (BD-TUD-002)
-- Rollback: supabase/rollback/20261210000900_down.sql
-- =============================================================================
-- 1. Verified email required for every authenticated write (RPCs + direct tables)
-- 2. Placeholder players: no session-flag authorization; caller-role based trigger
-- 3. Cross-league isolation: directory visibility, membership changes, same-league FKs
-- 4. Invitation-based membership (member invites, revocation, single use, expiry)
-- 5. Members-only league visibility by default; self-join off by default
-- 6. Audit log: block TRUNCATE as well as UPDATE/DELETE
-- =============================================================================
begin;

-- ---------------------------------------------------------------------------
-- 1. Email verification at the database layer
-- ---------------------------------------------------------------------------
-- Reads the real Supabase Auth column auth.users.email_confirmed_at. A magic-link
-- or OTP sign-in also sets it, so legitimate onboarding keeps working.
create or replace function private.is_verified()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from auth.users u
                 where u.id = (select auth.uid()) and u.email_confirmed_at is not null);
$$;
revoke all on function private.is_verified() from public;
grant execute on function private.is_verified() to anon, authenticated;

-- Every RPC already calls private.require_uid() first; it now also requires a
-- verified email, so all player AND organizer RPCs are covered in one place.
create or replace function private.require_uid()
returns uuid language plpgsql stable security definer set search_path = '' as $$
declare v uuid := (select auth.uid());
begin
  if v is null then raise exception 'authentication required' using errcode = '28000'; end if;
  if not exists (select 1 from auth.users u where u.id = v and u.email_confirmed_at is not null) then
    raise exception 'email address not verified' using errcode = '42501', hint = 'verify_email';
  end if;
  return v;
end $$;
revoke all on function private.require_uid() from public;

-- Read-only self profile stays available to an unverified account (so the app can show a
-- "verify your email" state) and now reports verification status explicitly.
create or replace function public.get_my_profile()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'player', to_jsonb(p) - 'created_by',
    'private', to_jsonb(pp) - 'player_id',
    'preferences', to_jsonb(pr) - 'player_id',
    'email_verified', private.is_verified(),
    'is_platform_admin', private.is_platform_admin(),
    'league_roles', coalesce((select jsonb_agg(jsonb_build_object('league_id', la.league_id, 'role', la.role))
                              from public.league_admins la where la.user_id = (select auth.uid())), '[]'::jsonb))
  from (select 1) one
  left join public.players p on p.user_id = (select auth.uid())
  left join public.player_private pp on pp.player_id = p.id
  left join public.player_preferences pr on pr.player_id = p.id
  where (select auth.uid()) is not null;
$$;

-- Direct table writes: a RESTRICTIVE policy is AND-ed with every permissive one,
-- so no existing or future permissive policy can let an unverified user write.
do $$
declare t text; cmd text;
begin
  foreach t in array array['players','player_private','player_preferences','leagues','venues','courts',
                           'seasons','divisions','play_sessions','session_courts','teams','team_members',
                           'notifications'] loop
    foreach cmd in array array['insert','update','delete'] loop
      if cmd = 'insert' then
        execute format('create policy %I on public.%I as restrictive for insert to authenticated with check (private.is_verified())',
                       t || '_verified_' || cmd, t);
      else
        execute format('create policy %I on public.%I as restrictive for %s to authenticated using (private.is_verified())',
                       t || '_verified_' || cmd, t, cmd);
      end if;
    end loop;
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 2. Placeholder players
-- ---------------------------------------------------------------------------
-- SECURITY INVOKER on purpose: current_user is then the real caller. Any insert
-- arriving through the Data API (anon/authenticated) is forced to belong to the
-- caller. Only SECURITY DEFINER code (admin_create_player, which checks the
-- league-scoped admin role) or the service role can create an unowned row.
-- The old 'tud.placeholder_insert' session flag is no longer consulted.
create or replace function private.players_set_owner()
returns trigger language plpgsql security invoker set search_path = '' as $$
begin
  if current_user in ('anon', 'authenticated') then
    new.user_id    := (select auth.uid());
    new.status     := 'active';
    new.created_by := (select auth.uid());
  end if;
  new.created_by := coalesce(new.created_by, (select auth.uid()));
  return new;
end $$;
revoke all on function private.players_set_owner() from public;

create or replace function public.admin_create_player(p_league_id uuid, p_display_name text, p_slug text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  perform private.require_uid();
  if not private.is_league_admin(p_league_id, 'admin') then raise exception 'league admin required' using errcode = '42501'; end if;
  perform private.enforce_rate_limit('admin_create_player', 50, interval '1 day');
  insert into public.players (display_name, slug, user_id, created_by)
  values (p_display_name, p_slug, null, (select auth.uid())) returning id into v_id;
  insert into public.league_members (league_id, player_id, member_type) values (p_league_id, v_id, 'guest');
  perform private.write_audit('player.admin_create', 'player', v_id, p_league_id, null, null,
    jsonb_build_object('display_name', p_display_name));
  return v_id;
end $$;

-- ---------------------------------------------------------------------------
-- 3. Cross-league isolation
-- ---------------------------------------------------------------------------
-- 3a. Directory: a player is listed only through a league the caller can view. Inactive
-- members stay visible so match history keeps their names; archived (removed) members do not.
drop policy players_public_read on public.players;
create policy players_public_read on public.players for select to anon, authenticated
  using (status = 'active' and is_directory_visible and exists (
           select 1 from public.league_members lm
           where lm.player_id = players.id and lm.status in ('active', 'inactive') and private.can_view_league(lm.league_id)));

-- 3b. Organizers can change the status of EXISTING members only. Adding someone
-- to a league happens through an accepted invitation or a placeholder. Otherwise an
-- organizer of league A could pull a league-B player in and read their contact details.
create or replace function public.admin_set_league_member(p_league_id uuid, p_player_id uuid, p_status public.record_status, p_reason text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_before jsonb;
begin
  perform private.require_uid();
  if not private.is_league_admin(p_league_id, 'admin') then raise exception 'league admin required' using errcode = '42501'; end if;
  select to_jsonb(lm) into v_before from public.league_members lm where league_id = p_league_id and player_id = p_player_id for update;
  if v_before is null then raise exception 'player is not a member of this league' using errcode = '42501'; end if;
  update public.league_members set status = p_status where league_id = p_league_id and player_id = p_player_id;
  perform private.write_audit('league_member.set_status', 'player', p_player_id, p_league_id, p_reason, v_before,
    jsonb_build_object('status', p_status));
end $$;

-- 3c. Same-league integrity: every referenced season/division/venue/court/session
-- must belong to the row's league. Enforced in the database, not the client.
create or replace function private.enforce_same_league()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_league uuid;
begin
  if tg_table_name = 'play_sessions' then
    if new.season_id is not null and not exists (select 1 from public.seasons where id = new.season_id and league_id = new.league_id) then
      raise exception 'season belongs to another league' using errcode = '23514'; end if;
    if new.division_id is not null and not exists (select 1 from public.divisions d join public.seasons s on s.id = d.season_id
                                                   where d.id = new.division_id and s.league_id = new.league_id) then
      raise exception 'division belongs to another league' using errcode = '23514'; end if;
    if new.venue_id is not null and not exists (select 1 from public.venues where id = new.venue_id and league_id = new.league_id) then
      raise exception 'venue belongs to another league' using errcode = '23514'; end if;
  elsif tg_table_name = 'matches' then
    if new.season_id is not null and not exists (select 1 from public.seasons where id = new.season_id and league_id = new.league_id) then
      raise exception 'season belongs to another league' using errcode = '23514'; end if;
    if new.division_id is not null and not exists (select 1 from public.divisions d join public.seasons s on s.id = d.season_id
                                                   where d.id = new.division_id and s.league_id = new.league_id) then
      raise exception 'division belongs to another league' using errcode = '23514'; end if;
    if new.session_id is not null and not exists (select 1 from public.play_sessions where id = new.session_id and league_id = new.league_id) then
      raise exception 'session belongs to another league' using errcode = '23514'; end if;
    if new.court_id is not null and not exists (select 1 from public.courts c join public.venues v on v.id = c.venue_id
                                                where c.id = new.court_id and v.league_id = new.league_id) then
      raise exception 'court belongs to another league' using errcode = '23514'; end if;
  elsif tg_table_name = 'session_courts' then
    select league_id into v_league from public.play_sessions where id = new.session_id;
    if not exists (select 1 from public.courts c join public.venues v on v.id = c.venue_id where c.id = new.court_id and v.league_id = v_league) then
      raise exception 'court belongs to another league' using errcode = '23514'; end if;
  elsif tg_table_name = 'teams' then
    if new.division_id is not null and not exists (select 1 from public.divisions where id = new.division_id and season_id = new.season_id) then
      raise exception 'division belongs to another season' using errcode = '23514'; end if;
  elsif tg_table_name = 'team_members' then
    if not exists (select 1 from public.teams t join public.seasons s on s.id = t.season_id
                   join public.league_members lm on lm.league_id = s.league_id and lm.player_id = new.player_id
                   where t.id = new.team_id) then
      raise exception 'player is not a member of this league' using errcode = '23514'; end if;
  end if;
  return new;
end $$;
revoke all on function private.enforce_same_league() from public;
create trigger play_sessions_same_league before insert or update on public.play_sessions
  for each row execute function private.enforce_same_league();
create trigger matches_same_league before insert or update on public.matches
  for each row execute function private.enforce_same_league();
create trigger session_courts_same_league before insert or update on public.session_courts
  for each row execute function private.enforce_same_league();
create trigger teams_same_league before insert or update on public.teams
  for each row execute function private.enforce_same_league();
create trigger team_members_same_league before insert or update on public.team_members
  for each row execute function private.enforce_same_league();

-- Moving a row to another league via UPDATE of league_id is not possible: table-level UPDATE
-- is replaced by column grants that leave league_id/venue_id/season_id(parent keys) out.
revoke update on public.venues, public.seasons, public.divisions, public.play_sessions, public.courts, public.teams from authenticated;
grant update (name, division_id) on public.teams to authenticated;
grant update (name, address, city, region, postal_code, maps_url, notes, status) on public.venues to authenticated;
grant update (label, is_indoor, surface, status) on public.courts to authenticated;
grant update (name, slug, starts_on, ends_on, status, scoring_rules) on public.seasons to authenticated;
grant update (name, format, skill_min, skill_max, sort_order) on public.divisions to authenticated;
grant update (season_id, division_id, venue_id, title, description, format, play_style, planned_rounds,
              starts_at, start_time_tbd, ends_at, capacity, waitlist_enabled, registration_opens_at,
              registration_closes_at, cancel_cutoff_at, status, cancelled_reason) on public.play_sessions to authenticated;
-- Session cancellation must go through admin_cancel_session (it notifies players).
create or replace function private.block_direct_cancel()
returns trigger language plpgsql security invoker set search_path = '' as $$
begin
  if current_user = 'authenticated' and new.status = 'cancelled' and old.status <> 'cancelled' then
    raise exception 'use admin_cancel_session to cancel a session' using errcode = '42501';
  end if;
  return new;
end $$;
revoke all on function private.block_direct_cancel() from public;
create trigger play_sessions_block_direct_cancel before update on public.play_sessions
  for each row execute function private.block_direct_cancel();

-- 3d. Registrations of a draft session are visible to league staff only (matches the
-- play_sessions draft rule, so a draft cannot be inferred through its registrations).
drop policy session_registrations_read on public.session_registrations;
create policy session_registrations_read on public.session_registrations for select to anon, authenticated
  using (exists (select 1 from public.play_sessions s where s.id = session_id and private.can_view_league(s.league_id)
                 and (s.status <> 'draft' or private.is_league_admin(s.league_id))));

-- ---------------------------------------------------------------------------
-- 4/5. Invitation-based membership; members-only by default
-- ---------------------------------------------------------------------------
alter table public.leagues alter column visibility set default 'members';
alter table public.leagues add column self_join_enabled boolean not null default false;
grant select (self_join_enabled) on public.leagues to anon, authenticated;
grant update (self_join_enabled) on public.leagues to authenticated;

alter table public.admin_invitations add column invite_type text not null default 'admin'
  check (invite_type in ('admin', 'member'));
alter table public.admin_invitations alter column role drop not null;
alter table public.admin_invitations add constraint admin_invitations_role_matches_type
  check ((invite_type = 'member' and role is null) or (invite_type = 'admin' and role is not null));
grant select (invite_type) on public.admin_invitations to authenticated;

create or replace function public.join_league(p_league_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.require_uid(); v_player uuid := private.current_player_id();
begin
  if v_player is null then raise exception 'complete your player profile first' using errcode = 'P0001'; end if;
  if not exists (select 1 from public.leagues where id = p_league_id and status = 'active' and self_join_enabled) then
    raise exception 'this league is invitation-only' using errcode = '42501';
  end if;
  insert into public.league_members (league_id, player_id) values (p_league_id, v_player)
  on conflict (league_id, player_id) do update set status = 'active'
    where public.league_members.status = 'inactive';
end $$;

create or replace function public.create_member_invitation(p_league_id uuid, p_email text)
returns text language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.require_uid(); v_token text; v_id uuid;
begin
  if not private.is_league_admin(p_league_id, 'admin') then raise exception 'league admin required' using errcode = '42501'; end if;
  if p_email !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'invalid email' using errcode = '22023'; end if;
  perform private.enforce_rate_limit('create_member_invitation', 60, interval '1 day');
  -- Re-inviting the same email supersedes any earlier open (or expired) invitation.
  update public.admin_invitations set revoked_at = now()
   where league_id = p_league_id and email = p_email and accepted_at is null and revoked_at is null;
  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  insert into public.admin_invitations (league_id, email, role, invite_type, token_hash, invited_by)
  values (p_league_id, p_email, null, 'member', extensions.digest(v_token, 'sha256'), v_uid) returning id into v_id;
  perform private.write_audit('invitation.create', 'admin_invitation', v_id, p_league_id, null, null,
    jsonb_build_object('email', p_email, 'type', 'member'));
  return v_token;
end $$;

create or replace function public.create_admin_invitation(p_league_id uuid, p_email text, p_role public.league_role)
returns text language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.require_uid(); v_token text; v_id uuid;
begin
  if not private.is_league_admin(p_league_id, 'owner') then raise exception 'league owner required' using errcode = '42501'; end if;
  if p_role is null or p_role = 'owner' then raise exception 'owner role cannot be invited' using errcode = '22023'; end if;
  if p_email !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'invalid email' using errcode = '22023'; end if;
  perform private.enforce_rate_limit('create_admin_invitation', 20, interval '1 day');
  -- Re-inviting the same email supersedes any earlier open (or expired) invitation.
  update public.admin_invitations set revoked_at = now()
   where league_id = p_league_id and email = p_email and accepted_at is null and revoked_at is null;
  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  insert into public.admin_invitations (league_id, email, role, invite_type, token_hash, invited_by)
  values (p_league_id, p_email, p_role, 'admin', extensions.digest(v_token, 'sha256'), v_uid) returning id into v_id;
  perform private.write_audit('invitation.create', 'admin_invitation', v_id, p_league_id, null, null,
    jsonb_build_object('email', p_email, 'role', p_role, 'type', 'admin'));
  return v_token;
end $$;

create or replace function public.revoke_invitation(p_invitation_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_inv public.admin_invitations;
begin
  perform private.require_uid();
  select * into v_inv from public.admin_invitations where id = p_invitation_id for update;
  if not found then raise exception 'invitation not found' using errcode = 'P0002'; end if;
  if not private.is_league_admin(v_inv.league_id, case when v_inv.invite_type = 'admin' then 'owner'::public.league_role else 'admin'::public.league_role end) then
    raise exception 'not allowed to revoke this invitation' using errcode = '42501';
  end if;
  if v_inv.accepted_at is not null or v_inv.revoked_at is not null then return; end if;
  update public.admin_invitations set revoked_at = now() where id = p_invitation_id;
  perform private.write_audit('invitation.revoke', 'admin_invitation', p_invitation_id, v_inv.league_id, null, null, null);
end $$;

-- Single entry point for accepting any invitation. Single-use, expiring, bound to the
-- verified email of the signed-in account.
create or replace function public.accept_invitation(p_token text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.require_uid(); v_inv public.admin_invitations; v_email text; v_player uuid; v_existing public.record_status;
begin
  perform private.enforce_rate_limit('accept_invitation', 10, interval '1 hour');
  select * into v_inv from public.admin_invitations
   where token_hash = extensions.digest(p_token, 'sha256') and accepted_at is null and revoked_at is null and expires_at > now()
   for update;
  if not found then raise exception 'invitation invalid, used, revoked or expired' using errcode = '42501'; end if;
  select email into v_email from auth.users where id = v_uid;
  if lower(v_email) <> lower(v_inv.email::text) then
    raise exception 'invitation was issued to a different email address' using errcode = '42501';
  end if;
  if v_inv.invite_type = 'admin' then
    insert into public.league_admins (league_id, user_id, role, granted_by)
    values (v_inv.league_id, v_uid, v_inv.role, v_inv.invited_by)
    on conflict (league_id, user_id) do update set role = excluded.role
      where public.league_admins.role <> 'owner';   -- never demote an owner through an invite
  else
    v_player := private.current_player_id();
    if v_player is null then raise exception 'complete your player profile first' using errcode = 'P0001'; end if;
    select status into v_existing from public.league_members where league_id = v_inv.league_id and player_id = v_player;
    if v_existing = 'archived' then raise exception 'removed from this league by an organizer' using errcode = '42501'; end if;
    insert into public.league_members (league_id, player_id) values (v_inv.league_id, v_player)
    on conflict (league_id, player_id) do update set status = 'active';
  end if;
  update public.admin_invitations set accepted_by = v_uid, accepted_at = now() where id = v_inv.id;
  perform private.write_audit('invitation.accept', 'admin_invitation', v_inv.id, v_inv.league_id, null, null,
    jsonb_build_object('type', v_inv.invite_type, 'role', v_inv.role));
  return v_inv.league_id;
end $$;

-- Backwards-compatible name used by BD-TUD-001 docs/tests.
create or replace function public.accept_admin_invitation(p_token text)
returns uuid language sql security definer set search_path = '' as $$
  select public.accept_invitation(p_token);
$$;

do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.proname in ('create_member_invitation', 'revoke_invitation',
                  'accept_invitation', 'accept_admin_invitation', 'create_admin_invitation', 'join_league',
                  'admin_set_league_member', 'admin_create_player') loop
    execute format('revoke all on function %s from public, anon', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;

-- ---------------------------------------------------------------------------
-- 6. Audit log: TRUNCATE is not covered by row triggers; block it too.
-- ---------------------------------------------------------------------------
create trigger audit_log_no_truncate before truncate on public.audit_log
  for each statement execute function private.audit_log_immutable();

-- ---------------------------------------------------------------------------
-- 8. Environment marker (seed safeguard). One row per database, written by a person
-- following the runbook, never by the app. The development seed refuses to run unless the
-- marker matches the target it was invoked for (and, for remote dev, an allow-listed project
-- ref). A 'production' marker can never be changed or removed.
-- ---------------------------------------------------------------------------
create table private.environment (
  singleton   boolean primary key default true check (singleton),
  name        text not null check (name in ('local', 'development', 'production')),
  project_ref text check (project_ref ~ '^[a-z0-9]{20}$'),
  set_at      timestamptz not null default now(),
  check (name = 'local' or project_ref is not null)
);
create or replace function private.environment_guard()
returns trigger language plpgsql security invoker set search_path = '' as $$
begin
  if tg_op in ('UPDATE', 'DELETE') and old.name = 'production' then
    raise exception 'the production environment marker is permanent';
  end if;
  return case when tg_op = 'DELETE' then old else new end;
end $$;
revoke all on function private.environment_guard() from public;
create trigger environment_guard before update or delete on private.environment
  for each row execute function private.environment_guard();
revoke all on private.environment from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 7. GraphQL: the frontend uses only the REST Data API. Hosted Supabase enables pg_graphql
-- by default, which would publish a second, introspectable API over the same tables. Remove
-- it to shrink the exposed surface (re-enable later with: create extension pg_graphql).
-- ---------------------------------------------------------------------------
do $$ begin
  drop extension if exists pg_graphql;
exception when insufficient_privilege then
  raise warning 'pg_graphql could not be dropped by this role; disable it in Dashboard > Database > Extensions';
end $$;

-- ---------------------------------------------------------------------------
-- 9. Covering indexes for foreign keys used by RLS checks and the same-league triggers
-- (Supabase performance advisor: unindexed_foreign_keys). Audit-only columns such as
-- created_by / granted_by are intentionally left unindexed at club scale.
-- ---------------------------------------------------------------------------
create index if not exists matches_court_id_fk_idx on public.matches (court_id);
create index if not exists matches_division_id_fk_idx on public.matches (division_id);
create index if not exists play_sessions_venue_id_fk_idx on public.play_sessions (venue_id);
create index if not exists play_sessions_division_id_fk_idx on public.play_sessions (division_id);
create index if not exists session_courts_court_id_fk_idx on public.session_courts (court_id);
create index if not exists teams_division_id_fk_idx on public.teams (division_id);
create index if not exists match_participants_team_id_fk_idx on public.match_participants (team_id);
create index if not exists score_submissions_submitted_by_player_fk_idx on public.score_submissions (submitted_by_player);
create index if not exists score_confirmations_player_id_fk_idx on public.score_confirmations (player_id);

commit;
