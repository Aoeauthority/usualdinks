-- =============================================================================
-- The Usual Dinks · Migration 0001 · Foundation, privilege hardening, helpers
-- Status: PROPOSED FOR REVIEW (BD-TUD-001). Not applied anywhere.
-- Target: a NEW, dedicated Supabase project for The Usual Dinks (dev first).
-- Rollback: rollback/20261210000100_down.sql
-- =============================================================================
-- Lessons applied from AoEAuthority:
--   * Supabase grants ALL on new public tables/functions to anon + authenticated
--     by default. We revoke those defaults FIRST, then grant explicitly per table.
--   * Postgres grants EXECUTE on every new function to PUBLIC. We revoke that.
--   * Helper functions live in a `private` schema that PostgREST never exposes.
-- =============================================================================

begin;

create schema if not exists extensions;
create extension if not exists citext with schema extensions;
create extension if not exists pgcrypto with schema extensions;  -- Supabase installs it here already

-- ---------------------------------------------------------------------------
-- 1. Default privilege hardening (applies to objects created after this point
--    by the role running migrations, i.e. `postgres` on Supabase).
-- ---------------------------------------------------------------------------
alter default privileges in schema public revoke all on tables    from anon, authenticated;
alter default privileges in schema public revoke all on sequences from anon, authenticated;
alter default privileges in schema public revoke all on functions from anon, authenticated, public;
alter default privileges revoke execute on functions from public;

-- ---------------------------------------------------------------------------
-- 2. Private schema: never added to the API's exposed schemas.
-- ---------------------------------------------------------------------------
create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated, service_role;
alter default privileges in schema private revoke execute on functions from public;

-- ---------------------------------------------------------------------------
-- 3. Shared enum types
-- ---------------------------------------------------------------------------
create type public.record_status     as enum ('active', 'inactive', 'archived');
create type public.league_role       as enum ('owner', 'admin', 'scorekeeper');
create type public.match_format      as enum ('singles', 'doubles');
create type public.season_status     as enum ('draft', 'registration', 'active', 'completed', 'archived');
create type public.session_status    as enum ('draft', 'scheduled', 'in_progress', 'cancelled', 'completed');  -- UI: scheduled=upcoming, in_progress=live
create type public.registration_status as enum ('registered', 'waitlisted', 'declined', 'cancelled', 'removed');  -- UI RSVP: registered="I'm in", declined/cancelled="Can't make it", no row="Not responded"
create type public.attendance_status as enum ('unknown', 'present', 'late', 'no_show', 'excused');
create type public.match_status      as enum ('scheduled', 'awaiting_confirmation', 'disputed', 'final', 'void');
create type public.submission_status as enum ('pending', 'confirmed', 'disputed', 'superseded', 'rejected', 'admin_entered');
create type public.confirmation_decision as enum ('confirm', 'dispute');

-- ---------------------------------------------------------------------------
-- 4. Generic updated_at trigger
-- ---------------------------------------------------------------------------
create or replace function private.touch_updated_at()
returns trigger language plpgsql set search_path = '' as $$
begin
  new.updated_at := now();
  return new;
end $$;

-- ---------------------------------------------------------------------------
-- 5. Platform administrators (tiny table, checked by every admin path)
-- ---------------------------------------------------------------------------
create table public.platform_admins (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  granted_by uuid references auth.users(id) on delete set null,
  granted_at timestamptz not null default now(),
  note       text check (char_length(note) <= 500)
);
alter table public.platform_admins enable row level security;
alter table public.platform_admins force row level security;
-- No grants to anon/authenticated at all: only service_role (dashboard/SQL) manages it.

create or replace function private.is_platform_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.platform_admins where user_id = (select auth.uid()));
$$;
revoke all on function private.is_platform_admin() from public;
grant execute on function private.is_platform_admin() to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 6. Audit log (append-only; written only by SECURITY DEFINER code)
-- ---------------------------------------------------------------------------
create table public.audit_log (
  id            bigint generated always as identity primary key,
  occurred_at   timestamptz not null default now(),
  actor_user_id uuid references auth.users(id) on delete set null,
  action        text not null check (action ~ '^[a-z_]+\.[a-z_]+$'),   -- e.g. match.admin_correct
  entity_type   text not null,
  entity_id     uuid,
  league_id     uuid,   -- FK added in 0003 once leagues exists
  reason        text check (char_length(reason) <= 1000),
  before_data   jsonb,
  after_data    jsonb
);
create index audit_log_entity_idx on public.audit_log (entity_type, entity_id, occurred_at desc);
create index audit_log_league_idx on public.audit_log (league_id, occurred_at desc);
create index audit_log_actor_idx  on public.audit_log (actor_user_id, occurred_at desc);
alter table public.audit_log enable row level security;
alter table public.audit_log force row level security;

create or replace function private.write_audit(
  p_action text, p_entity_type text, p_entity_id uuid, p_league_id uuid,
  p_reason text, p_before jsonb, p_after jsonb)
returns void language sql security definer set search_path = '' as $$
  insert into public.audit_log (actor_user_id, action, entity_type, entity_id, league_id, reason, before_data, after_data)
  values ((select auth.uid()), p_action, p_entity_type, p_entity_id, p_league_id, p_reason, p_before, p_after);
$$;
revoke all on function private.write_audit(text, text, uuid, uuid, text, jsonb, jsonb) from public, anon, authenticated;

-- Block UPDATE/DELETE on audit rows for everyone except superuser maintenance.
create or replace function private.audit_log_immutable()
returns trigger language plpgsql set search_path = '' as $$
begin
  raise exception 'audit_log is append-only';
end $$;
create trigger audit_log_no_update before update or delete on public.audit_log
  for each row execute function private.audit_log_immutable();

-- ---------------------------------------------------------------------------
-- 7. Rate limiting for sensitive RPCs (fixed window, per user per action)
-- ---------------------------------------------------------------------------
create table private.rate_limits (
  user_id      uuid not null,
  action       text not null,
  window_start timestamptz not null,
  hits         integer not null default 0,
  primary key (user_id, action, window_start)
);

create or replace function private.enforce_rate_limit(p_action text, p_max integer, p_window interval)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := (select auth.uid());
  v_window timestamptz := to_timestamp(floor(extract(epoch from now()) / extract(epoch from p_window)) * extract(epoch from p_window));
  v_hits integer;
begin
  if v_uid is null then
    raise exception 'authentication required' using errcode = '28000';
  end if;
  insert into private.rate_limits as r (user_id, action, window_start, hits)
  values (v_uid, p_action, v_window, 1)
  on conflict (user_id, action, window_start) do update set hits = r.hits + 1
  returning hits into v_hits;
  if v_hits > p_max then
    raise exception 'rate limit exceeded for %', p_action using errcode = 'P0429';
  end if;
end $$;
revoke all on function private.enforce_rate_limit(text, integer, interval) from public, anon, authenticated;

commit;
