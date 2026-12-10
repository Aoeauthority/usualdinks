-- =============================================================================
-- The Usual Dinks · Migration 0002 · Players, leagues, roles, invitations
-- Status: PROPOSED FOR REVIEW (BD-TUD-001). Not applied anywhere.
-- Rollback: rollback/20261210000200_down.sql
-- =============================================================================
begin;

-- ---------------------------------------------------------------------------
-- Players: public-facing profile. A player may exist without an account
-- (admin-created placeholder for someone who has not signed up yet) and is
-- linked to auth.users when that person claims it.
-- ---------------------------------------------------------------------------
create table public.players (
  id                   uuid primary key default gen_random_uuid(),
  user_id              uuid unique references auth.users(id) on delete set null,
  display_name         text not null check (char_length(btrim(display_name)) between 2 and 60),
  nickname             text check (char_length(nickname) <= 40),
  slug                 extensions.citext not null unique check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$' and char_length(slug) <= 60),
  avatar_url           text check (avatar_url is null or avatar_url ~ '^https://'),
  bio                  text check (char_length(bio) <= 500),
  home_city            text check (char_length(home_city) <= 80),
  self_rated_skill     numeric(2,1) check (self_rated_skill between 1.0 and 6.0),  -- self-reported, NOT DUPR
  dominant_hand        text check (dominant_hand in ('right', 'left', 'ambidextrous')),
  is_directory_visible boolean not null default true,
  status               public.record_status not null default 'active',
  created_by           uuid references auth.users(id) on delete set null,
  created_at           timestamptz not null default now(),
  updated_at           timestamptz not null default now()
);
create index players_display_name_idx on public.players (lower(display_name));
create index players_status_idx on public.players (status) where status = 'active';
create trigger players_touch before update on public.players
  for each row execute function private.touch_updated_at();

-- Private contact details, never visible to the public or other players.
create table public.player_private (
  player_id               uuid primary key references public.players(id) on delete cascade,
  phone                   text check (phone is null or phone ~ '^\+?[0-9 ()-]{7,20}$'),
  emergency_contact_name  text check (char_length(emergency_contact_name) <= 80),
  emergency_contact_phone text check (emergency_contact_phone is null or emergency_contact_phone ~ '^\+?[0-9 ()-]{7,20}$'),
  updated_at              timestamptz not null default now()
);
create trigger player_private_touch before update on public.player_private
  for each row execute function private.touch_updated_at();

create table public.player_preferences (
  player_id               uuid primary key references public.players(id) on delete cascade,
  -- First three mirror the existing dashboard checkboxes (001A).
  email_session_reminders boolean not null default true,
  email_court_assignments boolean not null default true,
  email_results_posted    boolean not null default false,
  email_score_requests    boolean not null default true,
  email_waitlist_updates  boolean not null default true,
  show_stats_publicly     boolean not null default true,
  preferred_format        public.match_format,
  updated_at              timestamptz not null default now()
);
create trigger player_preferences_touch before update on public.player_preferences
  for each row execute function private.touch_updated_at();

-- ---------------------------------------------------------------------------
-- Leagues and roles
-- ---------------------------------------------------------------------------
create table public.leagues (
  id                    uuid primary key default gen_random_uuid(),
  slug                  extensions.citext not null unique check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  name                  text not null check (char_length(btrim(name)) between 2 and 80),
  description           text check (char_length(description) <= 2000),
  visibility            text not null default 'public' check (visibility in ('public', 'members')),
  timezone              text not null,      -- IANA name; The Usual Dinks = America/New_York (Central Florida)
  standings_min_games   smallint not null default 3 check (standings_min_games between 0 and 50),
  status                public.record_status not null default 'active',
  default_scoring_rules jsonb not null default
    '{"games_to_win":1,"points_to_win":11,"win_by":2,"max_points":null}'::jsonb,
  created_by            uuid references auth.users(id) on delete set null,
  created_at            timestamptz not null default now(),
  updated_at            timestamptz not null default now()
);
create trigger leagues_touch before update on public.leagues
  for each row execute function private.touch_updated_at();
alter table public.audit_log
  add constraint audit_log_league_fk foreign key (league_id) references public.leagues(id) on delete set null;

create table public.league_admins (
  league_id  uuid not null references public.leagues(id) on delete cascade,
  user_id    uuid not null references auth.users(id) on delete cascade,
  role       public.league_role not null,
  granted_by uuid references auth.users(id) on delete set null,
  granted_at timestamptz not null default now(),
  primary key (league_id, user_id)
);
create index league_admins_user_idx on public.league_admins (user_id);

create table public.league_members (
  league_id   uuid not null references public.leagues(id) on delete cascade,
  player_id   uuid not null references public.players(id) on delete cascade,
  status      public.record_status not null default 'active',
  member_type text not null default 'member' check (member_type in ('member', 'guest')),  -- 001A 'guest' status
  joined_at timestamptz not null default now(),
  primary key (league_id, player_id)
);
create index league_members_player_idx on public.league_members (player_id);

create table public.admin_invitations (
  id          uuid primary key default gen_random_uuid(),
  league_id   uuid not null references public.leagues(id) on delete cascade,
  email       extensions.citext not null,
  role        public.league_role not null check (role <> 'owner'),
  token_hash  bytea not null unique,           -- sha256 of the emailed token; raw token never stored
  invited_by  uuid not null references auth.users(id) on delete cascade,
  expires_at  timestamptz not null default now() + interval '7 days',
  accepted_by uuid references auth.users(id) on delete set null,
  accepted_at timestamptz,
  revoked_at  timestamptz,
  created_at  timestamptz not null default now()
);
create index admin_invitations_league_idx on public.admin_invitations (league_id, created_at desc);
create unique index admin_invitations_open_uniq on public.admin_invitations (league_id, email)
  where accepted_at is null and revoked_at is null;

-- ---------------------------------------------------------------------------
-- Authorization helpers (SECURITY DEFINER to avoid RLS recursion; private schema)
-- ---------------------------------------------------------------------------
create or replace function private.current_player_id()
returns uuid language sql stable security definer set search_path = '' as $$
  select id from public.players where user_id = (select auth.uid());
$$;

create or replace function private.is_league_admin(p_league_id uuid, p_min_role public.league_role default 'scorekeeper')
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_platform_admin() or exists (
    select 1 from public.league_admins la
    where la.league_id = p_league_id
      and la.user_id = (select auth.uid())
      and case p_min_role
            when 'owner'       then la.role = 'owner'
            when 'admin'       then la.role in ('owner', 'admin')
            else true
          end);
$$;

create or replace function private.is_league_member(p_league_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.league_members lm
    join public.players p on p.id = lm.player_id
    where lm.league_id = p_league_id and lm.status = 'active' and p.user_id = (select auth.uid()));
$$;

-- Can the caller see a league's non-public data?
create or replace function private.can_view_league(p_league_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.leagues l where l.id = p_league_id and l.status = 'active' and l.visibility = 'public')
      or private.is_league_member(p_league_id)
      or private.is_league_admin(p_league_id);
$$;

-- Is the caller an admin of any league this player belongs to?
create or replace function private.admins_player(p_player_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_platform_admin() or exists (
    select 1 from public.league_members lm
    join public.league_admins la on la.league_id = lm.league_id
    where lm.player_id = p_player_id and la.user_id = (select auth.uid()) and la.role in ('owner', 'admin'));
$$;

revoke all on function private.current_player_id() from public;
revoke all on function private.is_league_admin(uuid, public.league_role) from public;
revoke all on function private.is_league_member(uuid) from public;
revoke all on function private.can_view_league(uuid) from public;
revoke all on function private.admins_player(uuid) from public;
-- anon needs can_view_league for public-read policies on league data.
grant execute on function private.can_view_league(uuid) to anon, authenticated;
grant execute on function private.current_player_id() to authenticated;
grant execute on function private.is_league_admin(uuid, public.league_role) to authenticated;
grant execute on function private.is_league_member(uuid) to authenticated;
grant execute on function private.admins_player(uuid) to authenticated;
grant execute on function private.is_platform_admin() to anon;  -- returns false for anon; needed inside can_view_league
-- Public-read policies on seasons/sessions call is_league_admin to reveal drafts to staff.
-- For anon it always returns false. Helpers are in `private`, which the API never exposes.
grant execute on function private.is_league_admin(uuid, public.league_role) to anon;
grant usage on schema private to anon;  -- functions only; no tables in private are granted

-- ---------------------------------------------------------------------------
-- RLS + explicit grants
-- ---------------------------------------------------------------------------
alter table public.players            enable row level security;
alter table public.player_private     enable row level security;
alter table public.player_preferences enable row level security;
alter table public.leagues            enable row level security;
alter table public.league_admins      enable row level security;
alter table public.league_members     enable row level security;
alter table public.admin_invitations  enable row level security;

-- players: public directory columns only (user_id and status are not exposed to anon)
grant select (id, display_name, nickname, slug, avatar_url, bio, home_city, self_rated_skill, dominant_hand, created_at)
  on public.players to anon, authenticated;
grant insert (display_name, nickname, slug, avatar_url, bio, home_city, self_rated_skill, dominant_hand, is_directory_visible)
  on public.players to authenticated;
grant update (display_name, nickname, avatar_url, bio, home_city, self_rated_skill, dominant_hand, is_directory_visible)
  on public.players to authenticated;
grant select (is_directory_visible, status) on public.players to authenticated;

create policy players_public_read on public.players for select to anon, authenticated
  using (status = 'active' and is_directory_visible);
create policy players_self_read on public.players for select to authenticated
  using (user_id = (select auth.uid()) or private.admins_player(id));
-- Self-onboarding: user_id is forced by trigger below, so it cannot be spoofed.
create policy players_self_insert on public.players for insert to authenticated
  with check (private.current_player_id() is null);
create policy players_self_update on public.players for update to authenticated
  using (user_id = (select auth.uid()) or private.admins_player(id))
  with check (user_id = (select auth.uid()) or private.admins_player(id));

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
create trigger players_set_owner before insert on public.players
  for each row execute function private.players_set_owner();

-- player_private: owner and that player's league admins only
grant select, insert, update on public.player_private to authenticated;
create policy player_private_rw on public.player_private for all to authenticated
  using (player_id = private.current_player_id() or private.admins_player(player_id))
  with check (player_id = private.current_player_id() or private.admins_player(player_id));

-- player_preferences: owner only
grant select, insert, update on public.player_preferences to authenticated;
create policy player_preferences_owner on public.player_preferences for all to authenticated
  using (player_id = private.current_player_id())
  with check (player_id = private.current_player_id());

-- leagues
grant select (id, slug, name, description, visibility, timezone, standings_min_games, status, default_scoring_rules, created_at)
  on public.leagues to anon, authenticated;
grant update (name, description, visibility, timezone, standings_min_games, status, default_scoring_rules) on public.leagues to authenticated;
create policy leagues_read on public.leagues for select to anon, authenticated
  using (private.can_view_league(id));
create policy leagues_admin_update on public.leagues for update to authenticated
  using (private.is_league_admin(id, 'admin')) with check (private.is_league_admin(id, 'admin'));
-- League creation: platform admins only in MVP, via RPC admin_create_league (migration 0006).

-- league_admins: readable by league admins; writes only via RPC
grant select on public.league_admins to authenticated;
create policy league_admins_read on public.league_admins for select to authenticated
  using (user_id = (select auth.uid()) or private.is_league_admin(league_id));

-- league_members: visible to those who can view the league; writes via RPC
grant select on public.league_members to anon, authenticated;
create policy league_members_read on public.league_members for select to anon, authenticated
  using (private.can_view_league(league_id));

-- admin_invitations: league owners/admins only; token_hash never selectable
grant select (id, league_id, email, role, invited_by, expires_at, accepted_at, revoked_at, created_at)
  on public.admin_invitations to authenticated;
create policy admin_invitations_read on public.admin_invitations for select to authenticated
  using (private.is_league_admin(league_id, 'admin'));

-- audit_log + platform_admins read access (tables created in 0001)
grant select on public.audit_log to authenticated;
create policy audit_log_admin_read on public.audit_log for select to authenticated
  using (private.is_platform_admin() or (league_id is not null and private.is_league_admin(league_id, 'admin')));
grant select on public.platform_admins to authenticated;
create policy platform_admins_self_read on public.platform_admins for select to authenticated
  using (user_id = (select auth.uid()));

commit;
