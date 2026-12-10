-- =============================================================================
-- The Usual Dinks · Migration 0006 · Server-side business operations (RPCs)
-- Status: PROPOSED FOR REVIEW (BD-TUD-001). Not applied anywhere.
-- Rollback: rollback/20261210000600_down.sql
-- =============================================================================
-- Rules for every function in this file:
--   * SECURITY DEFINER with `set search_path = ''` and fully-qualified names.
--   * EXECUTE revoked from PUBLIC and anon; granted to `authenticated` only.
--   * First statement checks the caller's identity/role. No dynamic SQL.
--   * Every admin write calls private.write_audit.
-- =============================================================================
begin;

-- ===========================================================================
-- Validation helpers
-- ===========================================================================
create or replace function private.require_uid()
returns uuid language plpgsql stable set search_path = '' as $$
declare v uuid := (select auth.uid());
begin
  if v is null then raise exception 'authentication required' using errcode = '28000'; end if;
  return v;
end $$;

-- Returns winning side (1|2) or raises. Rules: games_to_win, points_to_win, win_by, max_points.
create or replace function private.validate_games(p_games jsonb, p_rules jsonb)
returns smallint language plpgsql immutable set search_path = '' as $$
declare
  v_to_win  int := coalesce((p_rules->>'games_to_win')::int, 1);
  v_pts     int := coalesce((p_rules->>'points_to_win')::int, 11);
  v_by      int := coalesce((p_rules->>'win_by')::int, 2);
  v_cap     int := (p_rules->>'max_points')::int;
  v_g jsonb; v_a int; v_b int; v_hi int; v_lo int;
  v_w1 int := 0; v_w2 int := 0; v_n int;
begin
  if jsonb_typeof(p_games) <> 'array' then raise exception 'games must be an array' using errcode = '22023'; end if;
  v_n := jsonb_array_length(p_games);
  if v_n < v_to_win or v_n > v_to_win * 2 - 1 then
    raise exception 'expected between % and % games, got %', v_to_win, v_to_win * 2 - 1, v_n using errcode = '22023';
  end if;
  for v_g in select value from jsonb_array_elements(p_games) loop
    if v_w1 = v_to_win or v_w2 = v_to_win then
      raise exception 'extra game recorded after match was decided' using errcode = '22023';
    end if;
    if jsonb_typeof(v_g->'s1') <> 'number' or jsonb_typeof(v_g->'s2') <> 'number' then
      raise exception 'each game needs numeric s1 and s2' using errcode = '22023';
    end if;
    v_a := (v_g->>'s1')::int; v_b := (v_g->>'s2')::int;
    v_hi := greatest(v_a, v_b); v_lo := least(v_a, v_b);
    if v_lo < 0 or v_a = v_b then raise exception 'invalid game score %-%', v_a, v_b using errcode = '22023'; end if;
    if v_cap is not null and v_hi = v_cap then
      if v_hi - v_lo < 1 then raise exception 'invalid capped score %-%', v_a, v_b using errcode = '22023'; end if;
    elsif v_hi < v_pts or v_hi - v_lo < v_by or (v_hi > v_pts and v_hi - v_lo <> v_by) then
      raise exception 'score %-% does not satisfy to-%/win-by-% rules', v_a, v_b, v_pts, v_by using errcode = '22023';
    end if;
    if v_cap is not null and v_hi > v_cap then raise exception 'score exceeds cap %', v_cap using errcode = '22023'; end if;
    if v_a > v_b then v_w1 := v_w1 + 1; else v_w2 := v_w2 + 1; end if;
  end loop;
  if v_w1 = v_to_win then return 1; elsif v_w2 = v_to_win then return 2; end if;
  raise exception 'no side reached % game wins', v_to_win using errcode = '22023';
end $$;

-- Writes official games and marks the match final. Caller must have authorized.
create or replace function private.apply_final_score(p_match_id uuid, p_games jsonb, p_winner smallint)
returns void language plpgsql security definer set search_path = '' as $$
declare v_i int := 0; v_g jsonb;
begin
  delete from public.match_games where match_id = p_match_id;
  for v_g in select value from jsonb_array_elements(p_games) loop
    v_i := v_i + 1;
    insert into public.match_games (match_id, game_number, side1_points, side2_points)
    values (p_match_id, v_i, (v_g->>'s1')::smallint, (v_g->>'s2')::smallint);
  end loop;
  update public.matches
     set status = 'final', winner_side = p_winner, finalized_at = now(),
         finalized_by = (select auth.uid()), version = version + 1
   where id = p_match_id;
end $$;

revoke all on function private.require_uid() from public;
revoke all on function private.validate_games(jsonb, jsonb) from public;
revoke all on function private.apply_final_score(uuid, jsonb, smallint) from public, anon, authenticated;

-- ===========================================================================
-- League administration
-- ===========================================================================
create or replace function public.admin_create_league(p_slug text, p_name text, p_timezone text, p_description text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.require_uid(); v_id uuid;
begin
  if not private.is_platform_admin() then raise exception 'platform admin required' using errcode = '42501'; end if;
  if not exists (select 1 from pg_catalog.pg_timezone_names where name = p_timezone) then
    raise exception 'unknown timezone %', p_timezone using errcode = '22023';
  end if;
  insert into public.leagues (slug, name, timezone, description, created_by)
  values (p_slug, p_name, p_timezone, p_description, v_uid) returning id into v_id;
  insert into public.league_admins (league_id, user_id, role, granted_by) values (v_id, v_uid, 'owner', v_uid);
  perform private.write_audit('league.create', 'league', v_id, v_id, null, null,
    jsonb_build_object('slug', p_slug, 'name', p_name));
  return v_id;
end $$;

-- Player joins a public league (self-service). Members-only leagues need an admin.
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

-- Admin creates a placeholder player for someone without an account yet.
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

-- Invitations: returns the raw token ONCE so the invite email can be sent;
-- only its sha256 hash is stored.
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

-- ===========================================================================
-- Session registration, waitlist, cancellation, attendance
-- ===========================================================================
create or replace function public.register_for_session(p_session_id uuid)
returns table (reg_status public.registration_status, reg_waitlist_position integer)
language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := private.require_uid();
  v_player uuid := private.current_player_id();
  v_s public.play_sessions;
  v_taken int; v_pos int; v_existing public.session_registrations;
begin
  perform private.enforce_rate_limit('register_for_session', 30, interval '1 hour');
  if v_player is null then raise exception 'complete your player profile first' using errcode = 'P0001'; end if;
  select * into v_s from public.play_sessions where id = p_session_id for update;   -- serializes capacity checks
  if not found or v_s.status <> 'scheduled' then raise exception 'session not open' using errcode = 'P0001'; end if;
  if not exists (select 1 from public.league_members where league_id = v_s.league_id and player_id = v_player and status = 'active') then
    raise exception 'join the league before registering' using errcode = '42501';
  end if;
  if (v_s.registration_opens_at is not null and now() < v_s.registration_opens_at)
     or (v_s.registration_closes_at is not null and now() > v_s.registration_closes_at)
     or now() > v_s.starts_at then
    raise exception 'registration is closed' using errcode = 'P0001';
  end if;

  select * into v_existing from public.session_registrations r where r.session_id = p_session_id and r.player_id = v_player;
  if found and v_existing.status in ('registered', 'waitlisted') then
    return query select v_existing.status, v_existing.waitlist_position;   -- idempotent
    return;
  end if;
  if found and v_existing.status = 'removed' then raise exception 'removed by an admin' using errcode = '42501'; end if;

  select count(*) into v_taken from public.session_registrations r where r.session_id = p_session_id and r.status = 'registered';
  if v_s.capacity is null or v_taken < v_s.capacity then
    reg_status := 'registered'; reg_waitlist_position := null;
  elsif v_s.waitlist_enabled then
    select coalesce(max(r.waitlist_position), 0) + 1 into v_pos from public.session_registrations r
     where r.session_id = p_session_id and r.status = 'waitlisted';
    reg_status := 'waitlisted'; reg_waitlist_position := v_pos;
  else
    raise exception 'session is full' using errcode = 'P0001';
  end if;

  insert into public.session_registrations (session_id, player_id, status, waitlist_position)
  values (p_session_id, v_player, reg_status, reg_waitlist_position)
  on conflict (session_id, player_id) do update
    set status = excluded.status, waitlist_position = excluded.waitlist_position,
        registered_at = now(), cancelled_at = null, late_cancel = false, promoted_at = null;
  return next;
end $$;

-- Shared by player cancel and admin remove: promotes first waitlisted player.
create or replace function private.promote_from_waitlist(p_session_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_s public.play_sessions; v_taken int; v_next public.session_registrations; v_user uuid;
begin
  select * into v_s from public.play_sessions where id = p_session_id;
  select count(*) into v_taken from public.session_registrations where session_id = p_session_id and status = 'registered';
  if v_s.capacity is null then return; end if;   -- unlimited sessions never have a waitlist
  while v_taken < v_s.capacity loop
    select * into v_next from public.session_registrations
     where session_id = p_session_id and status = 'waitlisted' order by waitlist_position limit 1 for update;
    exit when not found;
    update public.session_registrations set status = 'registered', waitlist_position = null, promoted_at = now()
     where id = v_next.id;
    select user_id into v_user from public.players where id = v_next.player_id;
    perform private.notify(v_user, 'waitlist_promoted', 'You''re in! A spot opened up',
      v_s.title || ' on ' || to_char(v_s.starts_at, 'Mon DD'), '/sessions/' || v_s.id::text,
      jsonb_build_object('session_id', v_s.id), 'waitlist');
    v_taken := v_taken + 1;
  end loop;
end $$;
revoke all on function private.promote_from_waitlist(uuid) from public, anon, authenticated;

create or replace function public.cancel_session_registration(p_session_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_player uuid := private.current_player_id(); v_s public.play_sessions; v_r public.session_registrations;
begin
  perform private.require_uid();
  perform private.enforce_rate_limit('cancel_session_registration', 30, interval '1 hour');
  select * into v_s from public.play_sessions where id = p_session_id for update;
  if not found then raise exception 'session not found' using errcode = 'P0002'; end if;
  if v_player is null then raise exception 'complete your player profile first' using errcode = 'P0001'; end if;
  if now() >= v_s.starts_at then raise exception 'session already started' using errcode = 'P0001'; end if;
  select * into v_r from public.session_registrations where session_id = p_session_id and player_id = v_player for update;
  if not found then
    -- "Can't make it" without a prior RSVP: record a decline so the roster shows a response.
    if not exists (select 1 from public.league_members where league_id = v_s.league_id and player_id = v_player and status = 'active') then
      raise exception 'join the league first' using errcode = '42501';
    end if;
    insert into public.session_registrations (session_id, player_id, status) values (p_session_id, v_player, 'declined');
    return;
  end if;
  if v_r.status not in ('registered', 'waitlisted') then return; end if;   -- idempotent
  update public.session_registrations
     set status = 'cancelled', waitlist_position = null, cancelled_at = now(),
         late_cancel = (v_s.cancel_cutoff_at is not null and now() > v_s.cancel_cutoff_at and v_r.status = 'registered')
   where id = v_r.id;
  if v_r.status = 'registered' then perform private.promote_from_waitlist(p_session_id); end if;
end $$;

create or replace function public.admin_remove_registration(p_registration_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_r public.session_registrations; v_league uuid;
begin
  perform private.require_uid();
  select * into v_r from public.session_registrations where id = p_registration_id for update;
  if not found then raise exception 'registration not found' using errcode = 'P0002'; end if;
  select league_id into v_league from public.play_sessions where id = v_r.session_id for update;
  if not private.is_league_admin(v_league, 'admin') then raise exception 'league admin required' using errcode = '42501'; end if;
  if coalesce(btrim(p_reason), '') = '' then raise exception 'reason required' using errcode = '22023'; end if;
  update public.session_registrations set status = 'removed', waitlist_position = null, cancelled_at = now()
   where id = p_registration_id;
  if v_r.status = 'registered' then perform private.promote_from_waitlist(v_r.session_id); end if;
  perform private.write_audit('registration.admin_remove', 'session_registration', p_registration_id, v_league,
    p_reason, to_jsonb(v_r), jsonb_build_object('status', 'removed'));
end $$;

create or replace function public.admin_set_attendance(p_registration_id uuid, p_attendance public.attendance_status)
returns void language plpgsql security definer set search_path = '' as $$
declare v_league uuid; v_before jsonb;
begin
  perform private.require_uid();
  select s.league_id, to_jsonb(r) into v_league, v_before
    from public.session_registrations r join public.play_sessions s on s.id = r.session_id
   where r.id = p_registration_id;
  if v_league is null or not private.is_league_admin(v_league, 'scorekeeper') then
    raise exception 'league staff required' using errcode = '42501';
  end if;
  update public.session_registrations
     set attendance = p_attendance,
         checked_in_at = case when p_attendance in ('present', 'late') then coalesce(checked_in_at, now()) else null end
   where id = p_registration_id;
  perform private.write_audit('registration.set_attendance', 'session_registration', p_registration_id, v_league,
    null, v_before, jsonb_build_object('attendance', p_attendance));
end $$;

create or replace function public.admin_cancel_session(p_session_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_s public.play_sessions; v_user uuid;
begin
  perform private.require_uid();
  select * into v_s from public.play_sessions where id = p_session_id for update;
  if not found or not private.is_league_admin(v_s.league_id, 'admin') then raise exception 'league admin required' using errcode = '42501'; end if;
  if coalesce(btrim(p_reason), '') = '' then raise exception 'reason required' using errcode = '22023'; end if;
  update public.play_sessions set status = 'cancelled', cancelled_reason = p_reason where id = p_session_id;
  for v_user in select p.user_id from public.session_registrations r join public.players p on p.id = r.player_id
                 where r.session_id = p_session_id and r.status in ('registered', 'waitlisted') and p.user_id is not null loop
    perform private.notify(v_user, 'session_cancelled', 'Session cancelled: ' || v_s.title, p_reason,
      '/sessions/' || p_session_id::text, jsonb_build_object('session_id', p_session_id), 'session');
  end loop;
  perform private.write_audit('session.cancel', 'play_session', p_session_id, v_s.league_id, p_reason,
    to_jsonb(v_s), jsonb_build_object('status', 'cancelled'));
end $$;

-- ===========================================================================
-- Matches and scoring
-- ===========================================================================
create or replace function public.admin_create_match(
  p_league_id uuid, p_format public.match_format, p_side1 uuid[], p_side2 uuid[],
  p_season_id uuid default null, p_division_id uuid default null, p_session_id uuid default null,
  p_court_id uuid default null, p_round smallint default null, p_scheduled_at timestamptz default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid; v_rules jsonb; v_n int := case p_format when 'singles' then 1 else 2 end; v_p uuid;
begin
  perform private.require_uid();
  if not private.is_league_admin(p_league_id, 'scorekeeper') then raise exception 'league staff required' using errcode = '42501'; end if;
  if coalesce(array_length(p_side1, 1), 0) <> v_n or coalesce(array_length(p_side2, 1), 0) <> v_n then
    raise exception '% needs % player(s) per side', p_format, v_n using errcode = '22023';
  end if;
  if (select count(distinct x) from unnest(p_side1 || p_side2) x) <> v_n * 2 then
    raise exception 'a player cannot appear twice in one match' using errcode = '22023';
  end if;
  if exists (select 1 from unnest(p_side1 || p_side2) x
             where not exists (select 1 from public.league_members lm where lm.league_id = p_league_id and lm.player_id = x and lm.status = 'active')) then
    raise exception 'all players must be active league members' using errcode = '22023';
  end if;
  if p_season_id is not null and not exists (select 1 from public.seasons where id = p_season_id and league_id = p_league_id) then
    raise exception 'season does not belong to league' using errcode = '22023';
  end if;
  if p_session_id is not null and not exists (select 1 from public.play_sessions where id = p_session_id and league_id = p_league_id) then
    raise exception 'session does not belong to league' using errcode = '22023';
  end if;
  select coalesce(s.scoring_rules, l.default_scoring_rules) into v_rules
    from public.leagues l left join public.seasons s on s.id = p_season_id where l.id = p_league_id;
  insert into public.matches (league_id, season_id, division_id, session_id, court_id, format, round_number, scheduled_at, scoring_rules, created_by)
  values (p_league_id, p_season_id, p_division_id, p_session_id, p_court_id, p_format, p_round, p_scheduled_at, v_rules, (select auth.uid()))
  returning id into v_id;
  foreach v_p in array p_side1 loop insert into public.match_participants (match_id, player_id, side) values (v_id, v_p, 1); end loop;
  foreach v_p in array p_side2 loop insert into public.match_participants (match_id, player_id, side) values (v_id, v_p, 2); end loop;
  perform private.write_audit('match.create', 'match', v_id, p_league_id, null, null,
    jsonb_build_object('side1', p_side1, 'side2', p_side2, 'format', p_format));
  return v_id;
end $$;

-- A participant submits a score; the opposing side must confirm.
create or replace function public.submit_match_score(p_match_id uuid, p_games jsonb, p_idempotency_key uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := private.require_uid(); v_player uuid := private.current_player_id();
  v_m public.matches; v_side smallint; v_id uuid; v_user uuid;
begin
  perform private.enforce_rate_limit('submit_match_score', 20, interval '1 hour');
  select id into v_id from public.score_submissions where submitted_by_user = v_uid and idempotency_key = p_idempotency_key;
  if found then return v_id; end if;                                  -- retry-safe
  select * into v_m from public.matches where id = p_match_id for update;
  if not found then raise exception 'match not found' using errcode = 'P0002'; end if;
  select side into v_side from public.match_participants where match_id = p_match_id and player_id = v_player;
  if v_side is null then raise exception 'only match participants can submit scores' using errcode = '42501'; end if;
  if v_m.status not in ('scheduled') then
    raise exception 'match is % and cannot take a new submission', v_m.status using errcode = 'P0001';
  end if;
  perform private.validate_games(p_games, v_m.scoring_rules);
  insert into public.score_submissions (match_id, submitted_by_user, submitted_by_player, submitted_side, games, status, idempotency_key)
  values (p_match_id, v_uid, v_player, v_side, p_games, 'pending', p_idempotency_key) returning id into v_id;
  update public.matches set status = 'awaiting_confirmation' where id = p_match_id;
  for v_user in select p.user_id from public.match_participants mp join public.players p on p.id = mp.player_id
                 where mp.match_id = p_match_id and mp.side <> v_side and p.user_id is not null loop
    perform private.notify(v_user, 'score_confirmation_requested', 'Confirm your match score',
      'An opponent reported a score. Please confirm or dispute it.', '/matches/' || p_match_id::text,
      jsonb_build_object('match_id', p_match_id, 'submission_id', v_id), 'score');
  end loop;
  return v_id;
end $$;

-- Any participant on the OPPOSING side confirms (finalizes) or disputes.
create or replace function public.respond_to_score_submission(p_submission_id uuid, p_decision public.confirmation_decision, p_reason text default null)
returns public.match_status language plpgsql security definer set search_path = '' as $$
declare
  v_player uuid := private.current_player_id(); v_s public.score_submissions; v_m public.matches;
  v_side smallint; v_winner smallint; v_user uuid;
begin
  perform private.require_uid();
  perform private.enforce_rate_limit('respond_to_score_submission', 30, interval '1 hour');
  select * into v_s from public.score_submissions where id = p_submission_id for update;
  if not found then raise exception 'submission not found' using errcode = 'P0002'; end if;
  select * into v_m from public.matches where id = v_s.match_id for update;
  if v_s.status <> 'pending' then return v_m.status; end if;          -- idempotent
  select side into v_side from public.match_participants where match_id = v_s.match_id and player_id = v_player;
  if v_side is null or v_side = v_s.submitted_side then
    raise exception 'only an opponent can confirm or dispute' using errcode = '42501';
  end if;
  if p_decision = 'dispute' and coalesce(btrim(p_reason), '') = '' then
    raise exception 'please say what is wrong with the score' using errcode = '22023';
  end if;
  insert into public.score_confirmations (submission_id, player_id, decision, reason)
  values (p_submission_id, v_player, p_decision, p_reason);
  if p_decision = 'confirm' then
    v_winner := private.validate_games(v_s.games, v_m.scoring_rules);
    update public.score_submissions set status = 'confirmed', resolved_at = now() where id = p_submission_id;
    perform private.apply_final_score(v_m.id, v_s.games, v_winner);
    select user_id into v_user from public.players where id = v_s.submitted_by_player;
    perform private.notify(v_user, 'score_confirmed', 'Score confirmed', null, '/matches/' || v_m.id::text,
      jsonb_build_object('match_id', v_m.id), null);
    return 'final';
  else
    update public.score_submissions set status = 'disputed', resolved_at = now() where id = p_submission_id;
    update public.matches set status = 'disputed' where id = v_m.id;
    for v_user in select la.user_id from public.league_admins la where la.league_id = v_m.league_id and la.role in ('owner', 'admin') loop
      perform private.notify(v_user, 'score_disputed', 'Score disputed', p_reason, '/organizer/matches/' || v_m.id::text,
        jsonb_build_object('match_id', v_m.id, 'submission_id', p_submission_id), 'score');
    end loop;
    return 'disputed';
  end if;
end $$;

-- League staff enter or correct an official score (resolves disputes, fixes history).
create or replace function public.admin_record_match_score(p_match_id uuid, p_games jsonb, p_reason text, p_idempotency_key uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := private.require_uid(); v_m public.matches; v_winner smallint; v_id uuid; v_before jsonb; v_user uuid;
begin
  select id into v_id from public.score_submissions where submitted_by_user = v_uid and idempotency_key = p_idempotency_key;
  if found then return v_id; end if;
  select * into v_m from public.matches where id = p_match_id for update;
  if not found or not private.is_league_admin(v_m.league_id, 'scorekeeper') then raise exception 'league staff required' using errcode = '42501'; end if;
  if v_m.status = 'void' then raise exception 'match is void' using errcode = 'P0001'; end if;
  if v_m.status in ('final', 'disputed') and coalesce(btrim(p_reason), '') = '' then
    raise exception 'a reason is required to correct or resolve a score' using errcode = '22023';
  end if;
  v_winner := private.validate_games(p_games, v_m.scoring_rules);
  select jsonb_build_object('match', to_jsonb(v_m), 'games', coalesce(jsonb_agg(to_jsonb(g) order by g.game_number), '[]'::jsonb))
    into v_before from public.match_games g where g.match_id = p_match_id;
  update public.score_submissions set status = 'superseded', resolved_at = now()
   where match_id = p_match_id and status in ('pending', 'disputed');
  insert into public.score_submissions (match_id, submitted_by_user, games, status, idempotency_key, admin_reason)
  values (p_match_id, v_uid, p_games, 'admin_entered', p_idempotency_key, p_reason) returning id into v_id;
  perform private.apply_final_score(p_match_id, p_games, v_winner);
  perform private.write_audit(case when v_m.status = 'final' then 'match.admin_correct' else 'match.admin_record' end,
    'match', p_match_id, v_m.league_id, p_reason, v_before, jsonb_build_object('games', p_games, 'winner_side', v_winner));
  if v_m.status = 'final' then
    for v_user in select p.user_id from public.match_participants mp join public.players p on p.id = mp.player_id
                   where mp.match_id = p_match_id and p.user_id is not null loop
      perform private.notify(v_user, 'score_corrected', 'A match score was corrected', p_reason,
        '/matches/' || p_match_id::text, jsonb_build_object('match_id', p_match_id), null);
    end loop;
  end if;
  return v_id;
end $$;

create or replace function public.admin_void_match(p_match_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_m public.matches;
begin
  perform private.require_uid();
  select * into v_m from public.matches where id = p_match_id for update;
  if not found or not private.is_league_admin(v_m.league_id, 'admin') then raise exception 'league admin required' using errcode = '42501'; end if;
  if coalesce(btrim(p_reason), '') = '' then raise exception 'reason required' using errcode = '22023'; end if;
  update public.score_submissions set status = 'rejected', resolved_at = now() where match_id = p_match_id and status in ('pending', 'disputed');
  update public.matches set status = 'void', winner_side = null, finalized_at = null, version = version + 1 where id = p_match_id;
  perform private.write_audit('match.void', 'match', p_match_id, v_m.league_id, p_reason, to_jsonb(v_m), jsonb_build_object('status', 'void'));
end $$;

-- ===========================================================================
-- "Me" endpoint: own profile incl. private fields (avoids exposing user_id columns)
-- ===========================================================================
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

-- ===========================================================================
-- Lock down EXECUTE: authenticated only. anon gets nothing.
-- ===========================================================================
do $$
declare f record;
begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.proname in (
              'admin_create_league', 'join_league', 'admin_set_league_member', 'admin_create_player',
              'create_admin_invitation', 'accept_admin_invitation', 'register_for_session',
              'cancel_session_registration', 'admin_remove_registration', 'admin_set_attendance', 'admin_cancel_session',
              'admin_create_match', 'submit_match_score', 'respond_to_score_submission',
              'admin_record_match_score', 'admin_void_match', 'get_my_profile') loop
    execute format('revoke all on function %s from public, anon', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;

commit;
