-- =============================================================================
-- The Usual Dinks · Migration 0008 · Internal ratings (PHASE 5 — DEFERRED)
-- Status: PROPOSED FOR REVIEW. Do NOT apply until Shawn approves a rating
-- method (see 05_MATCH_SCORING_AND_RATINGS.md). Ratings are internal
-- "Usual Dinks ratings" and must never be labeled DUPR.
-- Rollback: rollback/20261210000800_down.sql
-- =============================================================================
begin;

create table public.player_ratings (
  player_id     uuid not null references public.players(id) on delete cascade,
  league_id     uuid not null references public.leagues(id) on delete cascade,
  format        public.match_format not null,
  system        text not null default 'glicko2' check (system in ('glicko2')),
  rating        numeric(7,2) not null,
  deviation     numeric(6,2) not null,
  volatility    numeric(8,6) not null,
  matches_rated integer not null default 0,
  updated_at    timestamptz not null default now(),
  primary key (player_id, league_id, format, system)
);

-- Append-only history; a full replay (after a correction) deletes and rebuilds
-- rows for affected matches inside one transaction run by the service role.
create table public.rating_history (
  id             bigint generated always as identity primary key,
  player_id      uuid not null references public.players(id) on delete cascade,
  league_id      uuid not null references public.leagues(id) on delete cascade,
  match_id       uuid not null references public.matches(id) on delete cascade,
  match_version  integer not null,
  format         public.match_format not null,
  system         text not null default 'glicko2',
  rating_before  numeric(7,2) not null,
  rating_after   numeric(7,2) not null,
  deviation_after numeric(6,2) not null,
  computed_at    timestamptz not null default now(),
  unique (player_id, match_id, system)
);
create index rating_history_player_idx on public.rating_history (player_id, computed_at desc);

alter table public.player_ratings enable row level security;
alter table public.rating_history enable row level security;
grant select on public.player_ratings, public.rating_history to anon, authenticated;
create policy player_ratings_read on public.player_ratings for select to anon, authenticated
  using (private.can_view_league(league_id) and private.stats_visible(player_id));
create policy rating_history_read on public.rating_history for select to anon, authenticated
  using (private.can_view_league(league_id) and private.stats_visible(player_id));
-- No insert/update grants: written only by the service-role rating job.

commit;
