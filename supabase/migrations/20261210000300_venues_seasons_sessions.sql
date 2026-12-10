-- =============================================================================
-- The Usual Dinks · Migration 0003 · Venues, courts, seasons, divisions,
-- playing sessions, registrations (incl. waitlist + attendance)
-- Status: PROPOSED FOR REVIEW (BD-TUD-001). Not applied anywhere.
-- Rollback: rollback/20261210000300_down.sql
-- =============================================================================
begin;

create table public.venues (
  id         uuid primary key default gen_random_uuid(),
  league_id  uuid not null references public.leagues(id) on delete cascade,
  name       text not null check (char_length(btrim(name)) between 2 and 100),
  address    text check (char_length(address) <= 200),
  city       text check (char_length(city) <= 80),
  region     text check (char_length(region) <= 80),
  postal_code text check (char_length(postal_code) <= 12),
  maps_url   text check (maps_url is null or maps_url ~ '^https://'),
  notes      text check (char_length(notes) <= 1000),
  status     public.record_status not null default 'active',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index venues_league_idx on public.venues (league_id);
create trigger venues_touch before update on public.venues for each row execute function private.touch_updated_at();

create table public.courts (
  id         uuid primary key default gen_random_uuid(),
  venue_id   uuid not null references public.venues(id) on delete cascade,
  label      text not null check (char_length(btrim(label)) between 1 and 40),
  is_indoor  boolean not null default false,
  surface    text check (char_length(surface) <= 40),
  status     public.record_status not null default 'active',
  created_at timestamptz not null default now(),
  unique (venue_id, label)
);

create table public.seasons (
  id            uuid primary key default gen_random_uuid(),
  league_id     uuid not null references public.leagues(id) on delete cascade,
  name          text not null check (char_length(btrim(name)) between 2 and 80),
  slug          extensions.citext not null check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  starts_on     date not null,
  ends_on       date not null,
  status        public.season_status not null default 'draft',
  scoring_rules jsonb,          -- null = inherit league default
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  unique (league_id, slug),
  check (ends_on >= starts_on)
);
create index seasons_league_idx on public.seasons (league_id, starts_on desc);
create trigger seasons_touch before update on public.seasons for each row execute function private.touch_updated_at();

create table public.divisions (
  id         uuid primary key default gen_random_uuid(),
  season_id  uuid not null references public.seasons(id) on delete cascade,
  name       text not null check (char_length(btrim(name)) between 1 and 60),
  format     public.match_format not null default 'doubles',
  skill_min  numeric(2,1) check (skill_min between 1.0 and 6.0),
  skill_max  numeric(2,1) check (skill_max between 1.0 and 6.0),
  sort_order smallint not null default 0,
  created_at timestamptz not null default now(),
  unique (season_id, name),
  check (skill_min is null or skill_max is null or skill_max >= skill_min)
);

-- "Playing session" = a scheduled meetup (open play / ladder night / league night).
-- Named play_sessions to avoid confusion with auth sessions.
create table public.play_sessions (
  id                     uuid primary key default gen_random_uuid(),
  league_id              uuid not null references public.leagues(id) on delete cascade,
  season_id              uuid references public.seasons(id) on delete set null,
  division_id            uuid references public.divisions(id) on delete set null,
  venue_id               uuid references public.venues(id) on delete set null,
  title                  text not null check (char_length(btrim(title)) between 2 and 100),
  description            text check (char_length(description) <= 2000),
  format                 public.match_format not null default 'doubles',
  play_style             text not null default 'rotating_partners'
                         check (play_style in ('rotating_partners', 'fixed_partners', 'round_robin', 'open_play')),
  planned_rounds         smallint check (planned_rounds between 1 and 30),   -- 001A "rounds"; null = not configured
  starts_at              timestamptz not null,
  start_time_tbd         boolean not null default false,   -- 001A shows "To be announced"; starts_at then holds the date only
  ends_at                timestamptz not null,
  capacity               integer check (capacity between 1 and 256),   -- null = no limit
  waitlist_enabled       boolean not null default true,
  registration_opens_at  timestamptz,
  registration_closes_at timestamptz,
  cancel_cutoff_at       timestamptz,     -- cancellations after this are flagged late
  status                 public.session_status not null default 'draft',
  cancelled_reason       text check (char_length(cancelled_reason) <= 500),
  created_by             uuid references auth.users(id) on delete set null,
  created_at             timestamptz not null default now(),
  updated_at             timestamptz not null default now(),
  check (ends_at > starts_at),
  check (registration_closes_at is null or registration_opens_at is null or registration_closes_at > registration_opens_at)
);
create index play_sessions_league_time_idx on public.play_sessions (league_id, starts_at);
create index play_sessions_season_idx on public.play_sessions (season_id, starts_at);
create index play_sessions_upcoming_idx on public.play_sessions (starts_at) where status = 'scheduled';
create trigger play_sessions_touch before update on public.play_sessions for each row execute function private.touch_updated_at();

create table public.session_courts (
  session_id uuid not null references public.play_sessions(id) on delete cascade,
  court_id   uuid not null references public.courts(id) on delete restrict,
  primary key (session_id, court_id)
);

-- One row per player per session. Waitlist and attendance live here rather than
-- in separate tables: a player is in exactly one state for a session, and a
-- separate waitlist table would duplicate that state.
create table public.session_registrations (
  id                uuid primary key default gen_random_uuid(),
  session_id        uuid not null references public.play_sessions(id) on delete cascade,
  player_id         uuid not null references public.players(id) on delete cascade,
  status            public.registration_status not null,
  waitlist_position integer check (waitlist_position > 0),
  registered_at     timestamptz not null default now(),
  promoted_at       timestamptz,
  cancelled_at      timestamptz,
  late_cancel       boolean not null default false,
  attendance        public.attendance_status not null default 'unknown',
  checked_in_at     timestamptz,
  updated_at        timestamptz not null default now(),
  unique (session_id, player_id),
  check ((status = 'waitlisted') = (waitlist_position is not null))
);
create index session_registrations_player_idx on public.session_registrations (player_id, registered_at desc);
create index session_registrations_session_status_idx on public.session_registrations (session_id, status, waitlist_position);
create trigger session_registrations_touch before update on public.session_registrations for each row execute function private.touch_updated_at();

-- ---------------------------------------------------------------------------
-- RLS + grants. Reads follow league visibility. All writes go through admin
-- policies (league admins) or the registration RPCs in 0006.
-- ---------------------------------------------------------------------------
alter table public.venues                enable row level security;
alter table public.courts                enable row level security;
alter table public.seasons               enable row level security;
alter table public.divisions             enable row level security;
alter table public.play_sessions         enable row level security;
alter table public.session_courts        enable row level security;
alter table public.session_registrations enable row level security;

grant select on public.venues, public.courts, public.seasons, public.divisions,
                public.play_sessions, public.session_courts to anon, authenticated;
grant insert, update on public.venues, public.courts, public.seasons, public.divisions,
                public.play_sessions to authenticated;
grant insert, delete on public.session_courts to authenticated;

create policy venues_read on public.venues for select to anon, authenticated using (private.can_view_league(league_id));
create policy venues_admin_ins on public.venues for insert to authenticated with check (private.is_league_admin(league_id, 'admin'));
create policy venues_admin_upd on public.venues for update to authenticated
  using (private.is_league_admin(league_id, 'admin')) with check (private.is_league_admin(league_id, 'admin'));

create policy courts_read on public.courts for select to anon, authenticated
  using (exists (select 1 from public.venues v where v.id = venue_id and private.can_view_league(v.league_id)));
create policy courts_admin_ins on public.courts for insert to authenticated
  with check (exists (select 1 from public.venues v where v.id = venue_id and private.is_league_admin(v.league_id, 'admin')));
create policy courts_admin_upd on public.courts for update to authenticated
  using (exists (select 1 from public.venues v where v.id = venue_id and private.is_league_admin(v.league_id, 'admin')))
  with check (exists (select 1 from public.venues v where v.id = venue_id and private.is_league_admin(v.league_id, 'admin')));

create policy seasons_read on public.seasons for select to anon, authenticated
  using (private.can_view_league(league_id) and (status <> 'draft' or private.is_league_admin(league_id)));
create policy seasons_admin_ins on public.seasons for insert to authenticated with check (private.is_league_admin(league_id, 'admin'));
create policy seasons_admin_upd on public.seasons for update to authenticated
  using (private.is_league_admin(league_id, 'admin')) with check (private.is_league_admin(league_id, 'admin'));

create policy divisions_read on public.divisions for select to anon, authenticated
  using (exists (select 1 from public.seasons s where s.id = season_id and private.can_view_league(s.league_id)));
create policy divisions_admin_ins on public.divisions for insert to authenticated
  with check (exists (select 1 from public.seasons s where s.id = season_id and private.is_league_admin(s.league_id, 'admin')));
create policy divisions_admin_upd on public.divisions for update to authenticated
  using (exists (select 1 from public.seasons s where s.id = season_id and private.is_league_admin(s.league_id, 'admin')))
  with check (exists (select 1 from public.seasons s where s.id = season_id and private.is_league_admin(s.league_id, 'admin')));

create policy play_sessions_read on public.play_sessions for select to anon, authenticated
  using (private.can_view_league(league_id) and (status <> 'draft' or private.is_league_admin(league_id)));
create policy play_sessions_admin_ins on public.play_sessions for insert to authenticated with check (private.is_league_admin(league_id, 'admin'));
create policy play_sessions_admin_upd on public.play_sessions for update to authenticated
  using (private.is_league_admin(league_id, 'admin')) with check (private.is_league_admin(league_id, 'admin'));

create policy session_courts_read on public.session_courts for select to anon, authenticated
  using (exists (select 1 from public.play_sessions s where s.id = session_id and private.can_view_league(s.league_id)));
create policy session_courts_admin on public.session_courts for all to authenticated
  using (exists (select 1 from public.play_sessions s where s.id = session_id and private.is_league_admin(s.league_id, 'admin')))
  with check (exists (select 1 from public.play_sessions s where s.id = session_id and private.is_league_admin(s.league_id, 'admin')));

-- Registrations: roster (who is coming) is visible to anyone who can view the
-- league; there is no private data on this table. Writes only via RPC.
grant select (id, session_id, player_id, status, waitlist_position, registered_at, attendance)
  on public.session_registrations to anon, authenticated;
create policy session_registrations_read on public.session_registrations for select to anon, authenticated
  using (exists (select 1 from public.play_sessions s where s.id = session_id and private.can_view_league(s.league_id)));

commit;
