-- =============================================================================
-- The Usual Dinks · Migration 0004 · Teams, matches, participants, games,
-- score submissions and confirmations
-- Status: PROPOSED FOR REVIEW (BD-TUD-001). Not applied anywhere.
-- Rollback: rollback/20261210000400_down.sql
-- =============================================================================
begin;

-- Fixed season teams (optional; used for team-format seasons). Rotating
-- partners at open play do NOT need a team row: the partnership is derived
-- from match_participants (see views in 0007).
create table public.teams (
  id          uuid primary key default gen_random_uuid(),
  season_id   uuid not null references public.seasons(id) on delete cascade,
  division_id uuid references public.divisions(id) on delete set null,
  name        text not null check (char_length(btrim(name)) between 1 and 60),
  created_at  timestamptz not null default now(),
  unique (season_id, name)
);
create table public.team_members (
  team_id   uuid not null references public.teams(id) on delete cascade,
  player_id uuid not null references public.players(id) on delete cascade,
  primary key (team_id, player_id)
);
create index team_members_player_idx on public.team_members (player_id);

create table public.matches (
  id             uuid primary key default gen_random_uuid(),
  league_id      uuid not null references public.leagues(id) on delete cascade,
  season_id      uuid references public.seasons(id) on delete set null,
  division_id    uuid references public.divisions(id) on delete set null,
  session_id     uuid references public.play_sessions(id) on delete set null,
  court_id       uuid references public.courts(id) on delete set null,
  format         public.match_format not null,
  round_number   smallint check (round_number > 0),
  scheduled_at   timestamptz,
  status         public.match_status not null default 'scheduled',
  scoring_rules  jsonb not null,                 -- snapshot at creation; later rule edits never rewrite history
  counts_for_standings boolean not null default true,
  winner_side    smallint check (winner_side in (1, 2)),
  finalized_at   timestamptz,
  finalized_by   uuid references auth.users(id) on delete set null,
  version        integer not null default 1,     -- bumped on every correction
  created_by     uuid references auth.users(id) on delete set null,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now(),
  check ((status = 'final') = (winner_side is not null and finalized_at is not null))
);
create index matches_league_idx  on public.matches (league_id, created_at desc);
create index matches_season_idx  on public.matches (season_id, status);
create index matches_session_idx on public.matches (session_id);
create index matches_final_idx   on public.matches (season_id, finalized_at) where status = 'final';
create trigger matches_touch before update on public.matches for each row execute function private.touch_updated_at();

create table public.match_participants (
  match_id  uuid not null references public.matches(id) on delete cascade,
  player_id uuid not null references public.players(id) on delete restrict,
  side      smallint not null check (side in (1, 2)),
  team_id   uuid references public.teams(id) on delete set null,
  primary key (match_id, player_id)
);
create index match_participants_player_idx on public.match_participants (player_id);

-- Official game scores. Written ONLY by the finalize/correct RPCs.
create table public.match_games (
  match_id     uuid not null references public.matches(id) on delete cascade,
  game_number  smallint not null check (game_number between 1 and 5),
  side1_points smallint not null check (side1_points between 0 and 99),
  side2_points smallint not null check (side2_points between 0 and 99),
  primary key (match_id, game_number),
  check (side1_points <> side2_points)
);

create table public.score_submissions (
  id                  uuid primary key default gen_random_uuid(),
  match_id            uuid not null references public.matches(id) on delete cascade,
  submitted_by_user   uuid not null references auth.users(id) on delete restrict,
  submitted_by_player uuid references public.players(id) on delete set null,   -- null for admin entries
  submitted_side      smallint check (submitted_side in (1, 2)),
  games               jsonb not null,             -- [{"s1":11,"s2":7}, ...] validated by RPC
  status              public.submission_status not null,
  idempotency_key     uuid not null,
  admin_reason        text check (char_length(admin_reason) <= 1000),
  created_at          timestamptz not null default now(),
  resolved_at         timestamptz,
  unique (submitted_by_user, idempotency_key)
);
-- At most one open submission per match (duplicate-submission guard).
create unique index score_submissions_one_pending on public.score_submissions (match_id) where status = 'pending';
create index score_submissions_match_idx on public.score_submissions (match_id, created_at desc);

create table public.score_confirmations (
  id            uuid primary key default gen_random_uuid(),
  submission_id uuid not null references public.score_submissions(id) on delete cascade,
  player_id     uuid not null references public.players(id) on delete cascade,
  decision      public.confirmation_decision not null,
  reason        text check (char_length(reason) <= 500),
  created_at    timestamptz not null default now(),
  unique (submission_id, player_id)
);

-- ---------------------------------------------------------------------------
-- RLS + grants. Public can read final results for visible leagues.
-- Players see pending/disputed details for their own matches.
-- NO direct insert/update grants for players: all writes via RPCs (0006).
-- ---------------------------------------------------------------------------
alter table public.teams               enable row level security;
alter table public.team_members        enable row level security;
alter table public.matches             enable row level security;
alter table public.match_participants  enable row level security;
alter table public.match_games         enable row level security;
alter table public.score_submissions   enable row level security;
alter table public.score_confirmations enable row level security;

create or replace function private.is_match_participant(p_match_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.match_participants mp
                 where mp.match_id = p_match_id and mp.player_id = private.current_player_id());
$$;
revoke all on function private.is_match_participant(uuid) from public;
grant execute on function private.is_match_participant(uuid) to authenticated;

grant select on public.teams, public.team_members, public.matches, public.match_participants, public.match_games
  to anon, authenticated;
grant insert, update, delete on public.teams, public.team_members to authenticated;

create policy teams_read on public.teams for select to anon, authenticated
  using (exists (select 1 from public.seasons s where s.id = season_id and private.can_view_league(s.league_id)));
create policy teams_admin on public.teams for all to authenticated
  using (exists (select 1 from public.seasons s where s.id = season_id and private.is_league_admin(s.league_id, 'admin')))
  with check (exists (select 1 from public.seasons s where s.id = season_id and private.is_league_admin(s.league_id, 'admin')));
create policy team_members_read on public.team_members for select to anon, authenticated
  using (exists (select 1 from public.teams t join public.seasons s on s.id = t.season_id
                 where t.id = team_id and private.can_view_league(s.league_id)));
create policy team_members_admin on public.team_members for all to authenticated
  using (exists (select 1 from public.teams t join public.seasons s on s.id = t.season_id
                 where t.id = team_id and private.is_league_admin(s.league_id, 'admin')))
  with check (exists (select 1 from public.teams t join public.seasons s on s.id = t.season_id
                 where t.id = team_id and private.is_league_admin(s.league_id, 'admin')));

create policy matches_read on public.matches for select to anon, authenticated
  using (private.can_view_league(league_id) and status in ('scheduled', 'final'));
create policy matches_read_involved on public.matches for select to authenticated
  using (private.is_match_participant(id) or private.is_league_admin(league_id));

create policy match_participants_read on public.match_participants for select to anon, authenticated
  using (exists (select 1 from public.matches m where m.id = match_id and private.can_view_league(m.league_id)));

create policy match_games_read on public.match_games for select to anon, authenticated
  using (exists (select 1 from public.matches m where m.id = match_id and m.status = 'final'
                 and private.can_view_league(m.league_id)));
create policy match_games_read_involved on public.match_games for select to authenticated
  using (exists (select 1 from public.matches m where m.id = match_id
                 and (private.is_match_participant(m.id) or private.is_league_admin(m.league_id))));

grant select (id, match_id, submitted_by_player, submitted_side, games, status, admin_reason, created_at, resolved_at)
  on public.score_submissions to authenticated;
create policy score_submissions_read on public.score_submissions for select to authenticated
  using (exists (select 1 from public.matches m where m.id = match_id
                 and (private.is_match_participant(m.id) or private.is_league_admin(m.league_id))));

grant select on public.score_confirmations to authenticated;
create policy score_confirmations_read on public.score_confirmations for select to authenticated
  using (exists (select 1 from public.score_submissions s join public.matches m on m.id = s.match_id
                 where s.id = submission_id
                   and (private.is_match_participant(m.id) or private.is_league_admin(m.league_id))));

commit;
