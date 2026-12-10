-- =============================================================================
-- BD-TUD-002 hardening + multi-league isolation suite.
-- Runs against a real local Supabase database (supabase start; supabase db reset)
--   psql "$DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/database/02_hardening_multileague.sql
-- Everything runs in ONE transaction that is rolled back, so the suite is re-runnable
-- and leaves no data behind. Every check raises on failure; each PASS line is one check.
-- Identities are switched exactly as PostgREST does it: SET ROLE anon|authenticated plus
-- the request.jwt.claim(s) settings that auth.uid() reads.
-- =============================================================================
\set ON_ERROR_STOP 1
begin;

-- ---------------------------------------------------------------- test helpers
create schema tst;
grant usage on schema tst to anon, authenticated;
create table tst.results (n serial, label text);
grant insert, select on tst.results to anon, authenticated;
grant usage on sequence tst.results_n_seq to anon, authenticated;

create function tst.as_user(p_uid uuid) returns void language plpgsql as $$
begin
  execute 'reset role';
  if p_uid is null then
    perform set_config('request.jwt.claim.sub', '', true);
    perform set_config('request.jwt.claims', '{"role":"anon"}', true);
    execute 'set local role anon';
  else
    perform set_config('request.jwt.claim.sub', p_uid::text, true);
    perform set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
    execute 'set local role authenticated';
  end if;
end $$;
create function tst.as_postgres() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claim.sub', '', true); perform set_config('request.jwt.claims', '', true); end $$;
create function tst.pass(p_label text) returns void language plpgsql as $$
begin insert into tst.results (label) values (p_label); raise notice 'PASS %', p_label; end $$;
create function tst.ok(p_cond boolean, p_label text) returns void language plpgsql as $$
begin
  if p_cond is distinct from true then raise exception 'FAIL %', p_label; end if;
  perform tst.pass(p_label);
end $$;
-- Expect the statement to fail with one of the given SQLSTATEs.
create function tst.err(p_sql text, p_codes text[], p_label text) returns void language plpgsql as $$
declare v_state text;
begin
  begin
    execute p_sql;
  exception when others then
    get stacked diagnostics v_state = returned_sqlstate;
    if v_state = any (p_codes) then perform tst.pass(p_label); return; end if;
    raise exception 'FAIL % (got % : %)', p_label, v_state, sqlerrm;
  end;
  raise exception 'FAIL % (statement succeeded)', p_label;
end $$;
create function tst.n(p_sql text) returns bigint language plpgsql as $$
declare v bigint; begin execute 'select count(*) from (' || p_sql || ') q' into v; return v; end $$;
-- Run a statement and return affected row count (for silent RLS filtering on UPDATE/DELETE).
create function tst.rows(p_sql text) returns bigint language plpgsql as $$
declare v bigint; begin execute p_sql; get diagnostics v = row_count; return v; end $$;
grant execute on all functions in schema tst to anon, authenticated;

-- ---------------------------------------------------------------- fixtures (as postgres)
-- Users: a..01 platform admin | ..11 L1 owner | ..12 L1 scorekeeper | ..13-17 L1 players
--        ..21 L2 owner | ..22 L2 player | ..31 unverified (L1 member) | ..32 unrelated verified
--        ..33/..34 verified, no profile yet
insert into auth.users (id, email, email_confirmed_at, aud, role) select
  ('a0000000-0000-4000-8000-0000000000' || s)::uuid, 'u' || s || '@example.test',
  case when s = '31' then null else now() end, 'authenticated', 'authenticated'
from unnest(array['01','11','12','13','14','15','16','17','21','22','31','32','33','34']) s;
insert into public.platform_admins (user_id) values ('a0000000-0000-4000-8000-000000000001');

insert into public.leagues (id, slug, name, timezone, created_by) values
  ('c0000000-0000-4000-8000-000000000001', 'usual-dinks-test', 'Usual Dinks (test)', 'America/New_York', 'a0000000-0000-4000-8000-000000000001'),
  ('c0000000-0000-4000-8000-000000000002', 'other-club-test',  'Other Club (test)',  'America/Chicago',  'a0000000-0000-4000-8000-000000000001');
insert into public.league_admins (league_id, user_id, role) values
  ('c0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000011', 'owner'),
  ('c0000000-0000-4000-8000-000000000001', 'a0000000-0000-4000-8000-000000000012', 'scorekeeper'),
  ('c0000000-0000-4000-8000-000000000002', 'a0000000-0000-4000-8000-000000000021', 'owner');

insert into public.players (id, user_id, display_name, slug) select
  ('b0000000-0000-4000-8000-0000000000' || s)::uuid, ('a0000000-0000-4000-8000-0000000000' || s)::uuid, 'Player ' || s, 'player-' || s
from unnest(array['13','14','15','16','17','22','31','32']) s;
insert into public.league_members (league_id, player_id) select 'c0000000-0000-4000-8000-000000000001', ('b0000000-0000-4000-8000-0000000000' || s)::uuid
from unnest(array['13','14','15','16','17','31']) s;
insert into public.league_members (league_id, player_id) values ('c0000000-0000-4000-8000-000000000002', 'b0000000-0000-4000-8000-000000000022');
insert into public.player_private (player_id, phone) select ('b0000000-0000-4000-8000-0000000000' || s)::uuid, '+1 555 000 00' || s
from unnest(array['13','14','22','32']) s;

insert into public.venues (id, league_id, name) values
  ('e0000000-0000-4000-8000-000000000001', 'c0000000-0000-4000-8000-000000000001', 'L1 Park'),
  ('e0000000-0000-4000-8000-000000000002', 'c0000000-0000-4000-8000-000000000002', 'L2 Park');
insert into public.courts (id, venue_id, label) values
  ('e0000000-0000-4000-8000-000000000011', 'e0000000-0000-4000-8000-000000000001', 'Court 1'),
  ('e0000000-0000-4000-8000-000000000012', 'e0000000-0000-4000-8000-000000000002', 'Court A');
insert into public.seasons (id, league_id, name, slug, starts_on, ends_on, status) values
  ('d0000000-0000-4000-8000-000000000001', 'c0000000-0000-4000-8000-000000000001', 'L1 2026', 'l1-2026', '2026-01-01', '2026-12-31', 'active'),
  ('d0000000-0000-4000-8000-000000000003', 'c0000000-0000-4000-8000-000000000001', 'L1 2027 draft', 'l1-2027', '2027-01-01', '2027-12-31', 'draft'),
  ('d0000000-0000-4000-8000-000000000002', 'c0000000-0000-4000-8000-000000000002', 'L2 2026', 'l2-2026', '2026-01-01', '2026-12-31', 'active');
insert into public.play_sessions (id, league_id, season_id, title, starts_at, ends_at, capacity, status, registration_closes_at) values
  ('f0000000-0000-4000-8000-000000000001', 'c0000000-0000-4000-8000-000000000001', 'd0000000-0000-4000-8000-000000000001', 'L1 cap-1 session', now() + interval '5 days', now() + interval '5 days 2 hours', 1, 'scheduled', null),
  ('f0000000-0000-4000-8000-000000000002', 'c0000000-0000-4000-8000-000000000001', null, 'L1 draft session', now() + interval '9 days', now() + interval '9 days 2 hours', null, 'draft', null),
  ('f0000000-0000-4000-8000-000000000003', 'c0000000-0000-4000-8000-000000000001', null, 'L1 closed session', now() + interval '2 days', now() + interval '2 days 2 hours', null, 'scheduled', now() - interval '1 hour'),
  ('f0000000-0000-4000-8000-000000000004', 'c0000000-0000-4000-8000-000000000001', null, 'L1 open session', now() + interval '6 days', now() + interval '6 days 2 hours', null, 'scheduled', null),
  ('f0000000-0000-4000-8000-000000000012', 'c0000000-0000-4000-8000-000000000002', null, 'L2 session', now() + interval '4 days', now() + interval '4 days 2 hours', null, 'scheduled', null);
-- One registration inside the draft session (should only be visible to staff).
insert into public.session_registrations (session_id, player_id, status) values
  ('f0000000-0000-4000-8000-000000000002', 'b0000000-0000-4000-8000-000000000013', 'registered'),
  ('f0000000-0000-4000-8000-000000000012', 'b0000000-0000-4000-8000-000000000022', 'registered');
-- Standings fixture: min games 1 so one match is enough to rank; two exact ties expected.
update public.leagues set standings_min_games = 1 where id = 'c0000000-0000-4000-8000-000000000001';

-- =============================================================================
-- H0 structural audit (as postgres)
-- =============================================================================
select tst.ok((select visibility from public.leagues where id = 'c0000000-0000-4000-8000-000000000001') = 'members'
              and not (select self_join_enabled from public.leagues where id = 'c0000000-0000-4000-8000-000000000001'),
              'H0.1 new leagues default to members-only and invitation-only');
select tst.ok(not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                          where n.nspname in ('public','private') and p.prosecdef
                            and pg_get_userbyid(p.proowner) <> 'postgres'),
              'H0.2 every SECURITY DEFINER function is owned by postgres');
select tst.ok(not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                          where n.nspname in ('public','private')
                            and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c = 'search_path=""')
                            and p.prosecdef),
              'H0.3 every SECURITY DEFINER function pins search_path to empty');
select tst.ok(not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                          where n.nspname = 'public' and p.prokind = 'f'
                            and p.oid not in (select objid from pg_depend where deptype = 'e')
                            and has_function_privilege('public', p.oid, 'EXECUTE')),
              'H0.4 no public-schema function is executable by PUBLIC');
select tst.ok(not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                          where n.nspname = 'public' and p.prokind = 'f'
                            and p.oid not in (select objid from pg_depend where deptype = 'e')
                            and has_function_privilege('anon', p.oid, 'EXECUTE')),
              'H0.5 anon cannot execute any public RPC (no anonymous administrative functions)');
select tst.ok(not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                          where n.nspname = 'public' and p.prokind = 'f'
                            and p.oid not in (select objid from pg_depend where deptype = 'e')
                            and p.prosrc ~* '\mexecute\M'),
              'H0.6 no public RPC executes dynamic SQL (no arbitrary SQL execution RPC)');
select tst.ok(not exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
                          where n.nspname = 'public' and c.relkind = 'v'
                            and not coalesce(c.reloptions @> array['security_invoker=true'], false)),
              'H0.7 every public view is security_invoker');
select tst.ok(not exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
                          where n.nspname = 'private' and c.relkind in ('r','v','m')
                            and (has_table_privilege('anon', c.oid, 'SELECT') or has_table_privilege('authenticated', c.oid, 'SELECT'))),
              'H0.8 no private-schema table or view is readable by API roles');
select tst.ok(not exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
                          where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity),
              'H0.9 RLS enabled on every public table');
select tst.ok(not has_column_privilege('authenticated', 'public.admin_invitations', 'token_hash', 'SELECT')
              and not has_column_privilege('anon', 'public.players', 'user_id', 'SELECT'),
              'H0.10 invitation token hashes and player->user links are not selectable');
select tst.ok(not has_table_privilege('authenticated', 'public.league_admins', 'INSERT')
              and not has_table_privilege('authenticated', 'public.league_admins', 'UPDATE')
              and not has_table_privilege('authenticated', 'public.platform_admins', 'INSERT')
              and not has_table_privilege('authenticated', 'public.league_members', 'INSERT'),
              'H0.11 role and membership tables have no direct write grants');
select tst.ok(not has_column_privilege('authenticated', 'public.play_sessions', 'league_id', 'UPDATE')
              and not has_column_privilege('authenticated', 'public.venues', 'league_id', 'UPDATE')
              and not has_column_privilege('authenticated', 'public.seasons', 'league_id', 'UPDATE')
              and not has_column_privilege('authenticated', 'public.courts', 'venue_id', 'UPDATE')
              and not has_column_privilege('authenticated', 'public.teams', 'season_id', 'UPDATE'),
              'H0.12 rows cannot be moved between leagues via UPDATE');
select private.write_audit('test.fixture', 'league', 'c0000000-0000-4000-8000-000000000001', 'c0000000-0000-4000-8000-000000000001', null, null, null);
select tst.err($$truncate public.audit_log$$, array['P0001'], 'H0.13 audit_log TRUNCATE blocked (even for postgres)');
select tst.err($$delete from public.audit_log$$, array['P0001'], 'H0.14 audit_log DELETE blocked (even for postgres)');

-- =============================================================================
-- H1 email verification enforced in the database
-- =============================================================================
select tst.as_user('a0000000-0000-4000-8000-000000000031');
select tst.err($$select * from public.register_for_session('f0000000-0000-4000-8000-000000000004')$$, array['42501'], 'H1.1 unverified: register_for_session refused');
select tst.err($$select public.join_league('c0000000-0000-4000-8000-000000000001')$$, array['42501'], 'H1.2 unverified: join_league refused');
select tst.ok((public.get_my_profile()->>'email_verified')::boolean = false, 'H1.3 unverified: can read own profile, flagged email_verified=false');
select tst.ok(tst.rows($$update public.players set bio = 'x' where id = 'b0000000-0000-4000-8000-000000000031'$$) = 0,
              'H1.4 unverified: cannot update own profile (restrictive policy)');
select tst.err($$insert into public.player_private (player_id, phone) values ('b0000000-0000-4000-8000-000000000031', '1')$$, array['42501'],
              'H1.5 unverified: cannot insert private contact row');
select tst.err($$insert into public.player_preferences (player_id) values ('b0000000-0000-4000-8000-000000000031')$$, array['42501'],
              'H1.6 unverified: cannot insert preferences');
select tst.ok(tst.n($$select 1 from public.leagues$$) = 1, 'H1.7 unverified: read access to own league still works');
select tst.as_user('a0000000-0000-4000-8000-000000000033');
select tst.ok(tst.rows($$insert into public.players (display_name, slug) values ('New Person', 'new-person')$$) = 1,
              'H1.8 verified new user can still onboard (create own profile)');

-- =============================================================================
-- H2 placeholder players: a session flag is not authorization
-- =============================================================================
select tst.as_postgres();
select tst.ok((select user_id from public.players where slug = 'new-person') = 'a0000000-0000-4000-8000-000000000033',
              'H2.1 direct profile insert is forced to belong to the caller');
select tst.as_user('a0000000-0000-4000-8000-000000000034');
select set_config('tud.placeholder_insert', 'on', true);
select tst.err($$insert into public.players (display_name, slug, user_id) values ('Null Owner', 'null-owner', null)$$, array['42501'], 'H2.2a client cannot supply players.user_id at all (column grant)');
insert into public.players (display_name, slug) values ('Flag Trick', 'flag-trick');
select tst.as_postgres();
select tst.ok((select user_id from public.players where slug = 'flag-trick') = 'a0000000-0000-4000-8000-000000000034',
              'H2.2 setting tud.placeholder_insert=on does not create an unowned player');
select tst.as_user('a0000000-0000-4000-8000-000000000013');
select tst.err($$select public.admin_create_player('c0000000-0000-4000-8000-000000000001', 'Ghost', 'ghost-1')$$, array['42501'], 'H2.3 ordinary player cannot create placeholder');
select tst.as_user('a0000000-0000-4000-8000-000000000012');
select tst.err($$select public.admin_create_player('c0000000-0000-4000-8000-000000000001', 'Ghost', 'ghost-2')$$, array['42501'], 'H2.4 scorekeeper cannot create placeholder');
select tst.as_user('a0000000-0000-4000-8000-000000000021');
select tst.err($$select public.admin_create_player('c0000000-0000-4000-8000-000000000001', 'Ghost', 'ghost-3')$$, array['42501'], 'H2.5 other-league organizer cannot create placeholder in L1');
select tst.as_user(null);
select tst.err($$select public.admin_create_player('c0000000-0000-4000-8000-000000000001', 'Ghost', 'ghost-4')$$, array['42501'], 'H2.6 anon cannot create placeholder');
select tst.as_user('a0000000-0000-4000-8000-000000000011');
select public.admin_create_player('c0000000-0000-4000-8000-000000000001', 'Guest Gina', 'guest-gina');
select tst.as_postgres();
select tst.ok((select user_id is null from public.players where slug = 'guest-gina')
              and (select count(*) from public.league_members lm join public.players p on p.id = lm.player_id where p.slug = 'guest-gina') = 1,
              'H2.7 league admin creates unowned placeholder scoped to their league only');

-- =============================================================================
-- H3 cross-league isolation
-- =============================================================================
select tst.as_user('a0000000-0000-4000-8000-000000000021');   -- L2 owner
select tst.ok(tst.n($$select 1 from public.leagues where id = 'c0000000-0000-4000-8000-000000000001'$$) = 0, 'H3.1 L2 organizer cannot see L1');
select tst.ok(tst.n($$select 1 from public.play_sessions where league_id = 'c0000000-0000-4000-8000-000000000001'$$) = 0, 'H3.2 L2 organizer cannot see L1 sessions');
select tst.ok(tst.n($$select 1 from public.player_private where player_id = 'b0000000-0000-4000-8000-000000000013'$$) = 0, 'H3.3 L2 organizer cannot read L1 contact details');
select tst.ok(tst.n($$select 1 from public.players where id = 'b0000000-0000-4000-8000-000000000013'$$) = 0, 'H3.4 L2 organizer cannot see L1 player directory');
select tst.err($$select public.admin_set_league_member('c0000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000013', 'archived')$$, array['42501'], 'H3.5 L2 organizer cannot change L1 membership');
select tst.err($$insert into public.play_sessions (league_id, title, starts_at) values ('c0000000-0000-4000-8000-000000000001', 'x', now() + interval '1 day')$$, array['42501'], 'H3.6 L2 organizer cannot create L1 session');
select tst.ok(tst.rows($$update public.play_sessions set title = 'pwned' where id = 'f0000000-0000-4000-8000-000000000001'$$) = 0, 'H3.7 L2 organizer cannot edit L1 session');
select tst.err($$select public.admin_cancel_session('f0000000-0000-4000-8000-000000000001', 'x')$$, array['42501'], 'H3.8 L2 organizer cannot cancel L1 session');
select tst.err($$select public.create_member_invitation('c0000000-0000-4000-8000-000000000001', 'x@example.test')$$, array['42501'], 'H3.9 L2 organizer cannot invite into L1');
select tst.err($$select public.admin_create_match('c0000000-0000-4000-8000-000000000001', 'doubles',
                   array['b0000000-0000-4000-8000-000000000013','b0000000-0000-4000-8000-000000000014']::uuid[],
                   array['b0000000-0000-4000-8000-000000000015','b0000000-0000-4000-8000-000000000016']::uuid[])$$, array['42501'], 'H3.10 L2 organizer cannot create L1 match');
select tst.as_user('a0000000-0000-4000-8000-000000000011');   -- L1 owner
select tst.err($$select public.admin_set_league_member('c0000000-0000-4000-8000-000000000001', 'b0000000-0000-4000-8000-000000000022', 'active')$$, array['42501'], 'H3.11 L1 organizer cannot pull an L2 player into L1');
select tst.ok(tst.n($$select 1 from public.player_private where player_id = 'b0000000-0000-4000-8000-000000000022'$$) = 0, 'H3.12 L1 organizer cannot read L2 player contact details');
select tst.err($$insert into public.play_sessions (league_id, venue_id, title, starts_at) values ('c0000000-0000-4000-8000-000000000001', 'e0000000-0000-4000-8000-000000000002', 'x', now() + interval '1 day')$$, array['23514'], 'H3.13 L1 session cannot use an L2 venue');
select tst.err($$insert into public.play_sessions (league_id, season_id, title, starts_at) values ('c0000000-0000-4000-8000-000000000001', 'd0000000-0000-4000-8000-000000000002', 'x', now() + interval '1 day')$$, array['23514'], 'H3.14 L1 session cannot use an L2 season');
select tst.err($$select public.admin_create_match('c0000000-0000-4000-8000-000000000001', 'doubles',
                   array['b0000000-0000-4000-8000-000000000013','b0000000-0000-4000-8000-000000000014']::uuid[],
                   array['b0000000-0000-4000-8000-000000000015','b0000000-0000-4000-8000-000000000016']::uuid[],
                   p_court_id => 'e0000000-0000-4000-8000-000000000012')$$, array['23514'], 'H3.15 L1 match cannot use an L2 court');
select tst.err($$select public.admin_create_match('c0000000-0000-4000-8000-000000000001', 'singles',
                   array['b0000000-0000-4000-8000-000000000013']::uuid[], array['b0000000-0000-4000-8000-000000000022']::uuid[])$$, array['22023'], 'H3.16 L1 match cannot include an L2 player');
select tst.err($$insert into public.session_courts (session_id, court_id) values ('f0000000-0000-4000-8000-000000000001', 'e0000000-0000-4000-8000-000000000012')$$, array['23514'], 'H3.17 L1 session cannot be assigned an L2 court');
select tst.err($$update public.play_sessions set league_id = 'c0000000-0000-4000-8000-000000000002' where id = 'f0000000-0000-4000-8000-000000000004'$$, array['42501'], 'H3.18 L1 organizer cannot move a session to another league');
select tst.as_user('a0000000-0000-4000-8000-000000000022');   -- L2 player
select tst.ok(tst.n($$select 1 from public.players where id in (select player_id from public.league_members where league_id = 'c0000000-0000-4000-8000-000000000001')$$) = 0
              and tst.n($$select 1 from public.players where id = 'b0000000-0000-4000-8000-000000000013'$$) = 0,
              'H3.19 L2 player cannot see L1 player directory');

-- =============================================================================
-- H4 members-only visibility: anon and unrelated users see nothing of either club
-- =============================================================================
select tst.as_user(null);
do $$ declare r record; v bigint; begin
  for r in select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
            where n.nspname = 'public' and c.relkind in ('r','v') and has_table_privilege('anon', c.oid, 'SELECT') loop
    execute format('select count(*) from public.%I', r.relname) into v;
    if v <> 0 then raise exception 'FAIL H4.1 anon sees % rows in %', v, r.relname; end if;
  end loop;
  -- column-granted tables (players etc.)
  for r in select table_name, min(column_name) col from information_schema.column_privileges
            where table_schema = 'public' and grantee = 'anon' and privilege_type = 'SELECT' group by table_name loop
    execute format('select count(%I) from public.%I', r.col, r.table_name) into v;
    if v <> 0 then raise exception 'FAIL H4.1 anon sees % rows in %', v, r.table_name; end if;
  end loop;
end $$;
select tst.pass('H4.1 anon sees zero rows in every readable table and view');
select tst.as_user('a0000000-0000-4000-8000-000000000032');   -- verified, has profile, no league
do $$ declare r record; v bigint; begin
  for r in select table_name, min(column_name) col from information_schema.column_privileges
            where table_schema = 'public' and grantee = 'authenticated' and privilege_type = 'SELECT'
              and table_name not in ('players','player_private','player_preferences','platform_admins','notifications','league_admins','admin_invitations','audit_log')
            group by table_name loop
    execute format('select count(%I) from public.%I', r.col, r.table_name) into v;
    if v <> 0 then raise exception 'FAIL H4.2 unrelated user sees % rows in %', v, r.table_name; end if;
  end loop;
end $$;
select tst.pass('H4.2 unrelated signed-in user sees zero league data rows in every table and view');
select tst.ok(tst.n($$select 1 from public.players$$) = 1, 'H4.3 unrelated user sees only their own player profile');
select tst.as_user('a0000000-0000-4000-8000-000000000013');   -- L1 member
select tst.ok(tst.n($$select 1 from public.leagues$$) = 1 and tst.n($$select 1 from public.play_sessions where league_id = 'c0000000-0000-4000-8000-000000000002'$$) = 0,
              'H4.4 L1 member sees L1 only, nothing from L2');

-- =============================================================================
-- H5 drafts
-- =============================================================================
select tst.ok(tst.n($$select 1 from public.play_sessions where status = 'draft'$$) = 0, 'H5.1 member cannot see draft session');
select tst.ok(tst.n($$select 1 from public.seasons where status = 'draft'$$) = 0, 'H5.2 member cannot see draft season');
select tst.ok(tst.n($$select 1 from public.session_registrations where session_id = 'f0000000-0000-4000-8000-000000000002'$$) = 0, 'H5.3 member cannot infer draft session via registrations');
select tst.err($$select * from public.register_for_session('f0000000-0000-4000-8000-000000000002')$$, array['P0001'], 'H5.4 member cannot register for draft session');
select tst.as_user('a0000000-0000-4000-8000-000000000012');   -- scorekeeper
select tst.ok(tst.n($$select 1 from public.play_sessions where status = 'draft'$$) = 1 and tst.n($$select 1 from public.seasons where status = 'draft'$$) = 1,
              'H5.5 league staff can see drafts');

-- =============================================================================
-- H6 private contact info and H7 stats visibility preferences
-- =============================================================================
select tst.ok(tst.n($$select 1 from public.player_private$$) = 0, 'H6.1 scorekeeper cannot read member contact details');
select tst.as_user('a0000000-0000-4000-8000-000000000013');
select tst.ok(tst.n($$select 1 from public.player_private$$) = 1, 'H6.2 player sees only own contact row');
select tst.ok(tst.rows($$update public.player_private set phone = 'x' where player_id = 'b0000000-0000-4000-8000-000000000014'$$) = 0, 'H6.3 player cannot edit another contact row');
select tst.as_user('a0000000-0000-4000-8000-000000000011');
select tst.ok(tst.n($$select 1 from public.player_private$$) = 2, 'H6.4 L1 owner sees L1 members contact rows only (2 of 4 fixtures)');

-- =============================================================================
-- H8 invitations: member invites, expiry, revocation, reuse, email binding
-- =============================================================================
select tst.as_user('a0000000-0000-4000-8000-000000000013');
select tst.err($$select public.join_league('c0000000-0000-4000-8000-000000000002')$$, array['42501'], 'H8.1 self-join refused for invitation-only league');
select tst.err($$select public.create_member_invitation('c0000000-0000-4000-8000-000000000001', 'u32@example.test')$$, array['42501'], 'H8.2 player cannot create member invitation');
select tst.as_user('a0000000-0000-4000-8000-000000000012');
select tst.err($$select public.create_member_invitation('c0000000-0000-4000-8000-000000000001', 'u32@example.test')$$, array['42501'], 'H8.3 scorekeeper cannot create member invitation');
select tst.err($$select public.create_admin_invitation('c0000000-0000-4000-8000-000000000001', 'u32@example.test', 'admin')$$, array['42501'], 'H8.4 scorekeeper cannot create admin invitation');
select tst.as_user('a0000000-0000-4000-8000-000000000011');
select tst.err($$select public.create_admin_invitation('c0000000-0000-4000-8000-000000000001', 'u32@example.test', 'owner')$$, array['22023'], 'H8.5 owner role cannot be granted by invitation');
-- expired
select set_config('tst.tok_expired', public.create_member_invitation('c0000000-0000-4000-8000-000000000001', 'u32@example.test'), true);
select tst.as_postgres();
update public.admin_invitations set expires_at = now() - interval '1 minute' where token_hash = extensions.digest(current_setting('tst.tok_expired'), 'sha256');
select tst.as_user('a0000000-0000-4000-8000-000000000032');
select tst.err(format('select public.accept_invitation(%L)', current_setting('tst.tok_expired')), array['42501'], 'H8.6 expired invitation refused');
-- revoked (via RPC; scorekeeper may not revoke)
select tst.as_user('a0000000-0000-4000-8000-000000000011');
select set_config('tst.tok_revoked', public.create_member_invitation('c0000000-0000-4000-8000-000000000001', 'u32@example.test'), true);
select tst.as_postgres();
select tst.ok((select revoked_at is not null from public.admin_invitations where token_hash = extensions.digest(current_setting('tst.tok_expired'), 'sha256')),
              'H8.7 re-inviting an email supersedes the earlier invitation');
select set_config('tst.rev_id', (select id::text from public.admin_invitations where token_hash = extensions.digest(current_setting('tst.tok_revoked'), 'sha256')), true);
select tst.as_user('a0000000-0000-4000-8000-000000000012');
select tst.err(format('select public.revoke_invitation(%L)', current_setting('tst.rev_id')), array['42501'], 'H8.8 scorekeeper cannot revoke invitations');
select tst.as_user('a0000000-0000-4000-8000-000000000011');
select public.revoke_invitation(current_setting('tst.rev_id')::uuid);
select tst.as_user('a0000000-0000-4000-8000-000000000032');
select tst.err(format('select public.accept_invitation(%L)', current_setting('tst.tok_revoked')), array['42501'], 'H8.9 revoked invitation refused');
-- valid
select tst.as_user('a0000000-0000-4000-8000-000000000011');
select set_config('tst.tok_ok', public.create_member_invitation('c0000000-0000-4000-8000-000000000001', 'u32@example.test'), true);
select tst.as_user('a0000000-0000-4000-8000-000000000034');   -- wrong account
select tst.err(format('select public.accept_invitation(%L)', current_setting('tst.tok_ok')), array['42501'], 'H8.10 invitation bound to invited email');
select tst.as_user('a0000000-0000-4000-8000-000000000032');
select public.accept_invitation(current_setting('tst.tok_ok'));
select tst.ok(tst.n($$select 1 from public.leagues where id = 'c0000000-0000-4000-8000-000000000001'$$) = 1, 'H8.11 accepted member invitation grants league visibility');
select tst.err(format('select public.accept_invitation(%L)', current_setting('tst.tok_ok')), array['42501'], 'H8.12 invitation token cannot be reused');
select tst.ok(not exists (select 1 from public.league_admins where user_id = 'a0000000-0000-4000-8000-000000000032'), 'H8.13 member invitation grants no staff role');
select tst.as_user('a0000000-0000-4000-8000-000000000011');
select tst.ok(tst.rows($$select public.revoke_invitation(id) from public.admin_invitations where accepted_at is not null$$) = 1
              and (select revoked_at is null from public.admin_invitations where accepted_at is not null), 'H8.14 revoking an accepted invitation is a no-op');

-- =============================================================================
-- H9 scorekeeper vs organizer, H13 unauthorized corrections
-- =============================================================================
select tst.as_user('a0000000-0000-4000-8000-000000000012');   -- scorekeeper
select set_config('tst.m1', public.admin_create_match('c0000000-0000-4000-8000-000000000001', 'doubles',
  array['b0000000-0000-4000-8000-000000000013','b0000000-0000-4000-8000-000000000014']::uuid[],
  array['b0000000-0000-4000-8000-000000000015','b0000000-0000-4000-8000-000000000016']::uuid[],
  p_season_id => 'd0000000-0000-4000-8000-000000000001', p_court_id => 'e0000000-0000-4000-8000-000000000011')::text, true);
select tst.pass('H9.1 scorekeeper can create a match');
select public.admin_record_match_score(current_setting('tst.m1')::uuid, '[{"s1":11,"s2":5}]', null, gen_random_uuid());
select tst.pass('H9.2 scorekeeper can record a score');
select tst.err(format($$select public.admin_void_match(%L, 'x')$$, current_setting('tst.m1')), array['42501'], 'H9.3 scorekeeper cannot void a match');
select tst.err($$select public.admin_cancel_session('f0000000-0000-4000-8000-000000000004', 'x')$$, array['42501'], 'H9.4 scorekeeper cannot cancel a session');
select tst.ok(tst.rows($$update public.leagues set name = 'x'$$) = 0, 'H9.5 scorekeeper cannot edit league settings');
select tst.err($$insert into public.play_sessions (league_id, title, starts_at) values ('c0000000-0000-4000-8000-000000000001', 'x', now() + interval '1 day')$$, array['42501'], 'H9.6 scorekeeper cannot create sessions');
select tst.err(format($$select public.admin_record_match_score(%L, '[{"s1":5,"s2":11}]', '', gen_random_uuid())$$, current_setting('tst.m1')), array['22023'], 'H13.1 correcting a final score requires a reason');
select tst.as_user('a0000000-0000-4000-8000-000000000013');   -- participant player
select tst.err(format($$select public.admin_record_match_score(%L, '[{"s1":11,"s2":0}]', 'mine', gen_random_uuid())$$, current_setting('tst.m1')), array['42501'], 'H13.2 player cannot correct a final score');
select tst.as_user('a0000000-0000-4000-8000-000000000021');
select tst.err(format($$select public.admin_record_match_score(%L, '[{"s1":11,"s2":0}]', 'x', gen_random_uuid())$$, current_setting('tst.m1')), array['42501'], 'H13.3 other-league organizer cannot correct a score');
select tst.err(format($$select public.admin_void_match(%L, 'x')$$, current_setting('tst.m1')), array['42501'], 'H13.4 other-league organizer cannot void a match');

-- =============================================================================
-- H16 standings: exact ties share a rank; unconfirmed results excluded
-- =============================================================================
select tst.as_user('a0000000-0000-4000-8000-000000000013');
select tst.ok((select array_agg(rank order by rank, player_id) from public.v_season_standings where season_id = 'd0000000-0000-4000-8000-000000000001') = array[1,1,3,3]::bigint[],
              'H16.1 exact ties share a rank (1,1,3,3)');
select tst.as_user('a0000000-0000-4000-8000-000000000011');
select set_config('tst.m2', public.admin_create_match('c0000000-0000-4000-8000-000000000001', 'singles',
  array['b0000000-0000-4000-8000-000000000013']::uuid[], array['b0000000-0000-4000-8000-000000000017']::uuid[],
  p_season_id => 'd0000000-0000-4000-8000-000000000001')::text, true);
select tst.as_user('a0000000-0000-4000-8000-000000000013');
select public.submit_match_score(current_setting('tst.m2')::uuid, '[{"s1":11,"s2":1}]', gen_random_uuid());
select tst.ok(tst.n($$select 1 from public.v_season_standings where player_id = 'b0000000-0000-4000-8000-000000000017'$$) = 0
              and (select wins from public.v_season_standings where player_id = 'b0000000-0000-4000-8000-000000000013') = 1,
              'H16.2 pending (unconfirmed) result excluded from standings');

-- H7 stats visibility preference
select tst.as_user('a0000000-0000-4000-8000-000000000014');
insert into public.player_preferences (player_id, show_stats_publicly) values ('b0000000-0000-4000-8000-000000000014', false);
select tst.ok(tst.n($$select 1 from public.v_player_stats where player_id = 'b0000000-0000-4000-8000-000000000014'$$) = 1, 'H7.1 player still sees own hidden stats');
select tst.as_user('a0000000-0000-4000-8000-000000000015');
select tst.ok(tst.n($$select 1 from public.v_player_stats where player_id = 'b0000000-0000-4000-8000-000000000014'$$) = 0
              and tst.n($$select 1 from public.v_partnership_stats where player_id = 'b0000000-0000-4000-8000-000000000014'$$) = 0
              and tst.n($$select 1 from public.v_head_to_head where player_id = 'b0000000-0000-4000-8000-000000000014'$$) = 0,
              'H7.2 other members cannot see personal stat pages of a player who hid them');
select tst.ok(tst.n($$select 1 from public.v_season_standings where player_id = 'b0000000-0000-4000-8000-000000000014'$$) = 1,
              'H7.2b by design, league standings still list the player (members-only league record)');
select tst.as_user('a0000000-0000-4000-8000-000000000011');
select tst.ok(tst.n($$select 1 from public.v_player_stats where player_id = 'b0000000-0000-4000-8000-000000000014'$$) = 1, 'H7.3 league organizer still sees hidden stats');

-- =============================================================================
-- H10 cancellation, H11 registration deadline, H12 waitlist promotion
-- =============================================================================
select tst.err($$update public.play_sessions set status = 'cancelled' where id = 'f0000000-0000-4000-8000-000000000003'$$, array['42501'], 'H10.1 direct status=cancelled update refused (must use RPC)');
select tst.as_user('a0000000-0000-4000-8000-000000000013');
select tst.err($$select * from public.register_for_session('f0000000-0000-4000-8000-000000000003')$$, array['P0001'], 'H11.1 registration after deadline refused');
select * from public.register_for_session('f0000000-0000-4000-8000-000000000001');
select tst.as_user('a0000000-0000-4000-8000-000000000014');
select tst.ok((select reg_status from public.register_for_session('f0000000-0000-4000-8000-000000000001')) = 'waitlisted', 'H12.1 second player waitlisted at capacity 1');
select tst.as_user('a0000000-0000-4000-8000-000000000013');
select public.cancel_session_registration('f0000000-0000-4000-8000-000000000001');
select tst.as_user('a0000000-0000-4000-8000-000000000014');
select tst.ok((select status from public.session_registrations where session_id = 'f0000000-0000-4000-8000-000000000001' and player_id = 'b0000000-0000-4000-8000-000000000014') = 'registered'
              and tst.n($$select 1 from public.notifications where type = 'waitlist_promoted'$$) = 1, 'H12.2 waitlisted player auto-promoted and notified');
select tst.as_user('a0000000-0000-4000-8000-000000000011');
select public.admin_cancel_session('f0000000-0000-4000-8000-000000000001', 'Rain');
select tst.as_user('a0000000-0000-4000-8000-000000000014');
select tst.ok(tst.n($$select 1 from public.notifications where type = 'session_cancelled'$$) = 1, 'H10.2 RPC cancellation notifies registered players');
select tst.err($$select * from public.register_for_session('f0000000-0000-4000-8000-000000000001')$$, array['P0001'], 'H10.3 cannot register for a cancelled session');

-- =============================================================================
-- H14 notification ownership
-- =============================================================================
select tst.as_user('a0000000-0000-4000-8000-000000000013');
select tst.ok(tst.n($$select 1 from public.notifications$$) = 0, 'H14.1 player cannot read another player''s notifications');
select tst.ok(tst.rows($$update public.notifications set read_at = now()$$) = 0, 'H14.2 player cannot mark another player''s notifications read');
select tst.as_user('a0000000-0000-4000-8000-000000000014');
select tst.err($$update public.notifications set title = 'x'$$, array['42501'], 'H14.3 owner can only change read_at');
select tst.err($$insert into public.notifications (user_id, type, title) values ('a0000000-0000-4000-8000-000000000013', 'general', 'spoof')$$, array['42501'], 'H14.4 nobody can insert notifications directly');
select tst.err($$delete from public.notifications$$, array['42501'], 'H14.5 notifications cannot be deleted by players');

-- =============================================================================
-- H15 rate limit enforcement
-- =============================================================================
select tst.as_user('a0000000-0000-4000-8000-000000000016');
do $$ begin for i in 1..30 loop perform public.register_for_session('f0000000-0000-4000-8000-000000000004'); end loop; end $$;
select tst.err($$select * from public.register_for_session('f0000000-0000-4000-8000-000000000004')$$, array['P0429'], 'H15.1 31st registration call in an hour is rate limited');
select tst.as_user('a0000000-0000-4000-8000-000000000011');
do $$ declare limited boolean := false; begin
  for i in 1..100 loop
    begin perform public.create_member_invitation('c0000000-0000-4000-8000-000000000001', 'bulk' || i || '@example.test');
    exception when sqlstate 'P0429' then limited := true; exit; end;
  end loop;
  if not limited then raise exception 'FAIL H15.2 no rate limit after 100 invitations'; end if;
end $$;
select tst.as_postgres();
select tst.ok((select count(*) from public.admin_invitations where invited_by = 'a0000000-0000-4000-8000-000000000011') = 60,
              'H15.2 invitations stop at exactly 60 per organizer per day');

-- =============================================================================
-- H17 every exposed view: no authorization bypass for an L2 member
-- =============================================================================
select tst.as_user('a0000000-0000-4000-8000-000000000022');
do $$ declare r record; v bigint; begin
  for r in select c.relname, exists (select 1 from information_schema.columns ic where ic.table_schema = 'public' and ic.table_name = c.relname and ic.column_name = 'league_id') has_league
             from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind = 'v' loop
    if r.has_league then
      execute format('select count(*) from public.%I where league_id <> %L', r.relname, 'c0000000-0000-4000-8000-000000000002') into v;
    else
      execute format('select count(*) from public.%I where player_id <> %L', r.relname, 'b0000000-0000-4000-8000-000000000022') into v;
    end if;
    if v <> 0 then raise exception 'FAIL H17 view % leaks % foreign rows to an L2 member', r.relname, v; end if;
  end loop;
end $$;
select tst.pass('H17.1 no public view returns L1 rows to an L2 member');
select tst.as_postgres();
select tst.ok((select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind = 'v') = 5,
              'H17.2 view inventory is the expected 5 (new views must be added to this suite)');

-- H4.5/H4.6 inactive members stay listed (match history keeps names); archived members do not
select tst.as_postgres();
update public.league_members set status = 'inactive' where player_id = 'b0000000-0000-4000-8000-000000000015';
update public.league_members set status = 'archived' where player_id = 'b0000000-0000-4000-8000-000000000016';
select tst.as_user('a0000000-0000-4000-8000-000000000013');
select tst.ok(tst.n($$select 1 from public.players where id = 'b0000000-0000-4000-8000-000000000015'$$) = 1, 'H4.5 inactive member still visible to league members');
select tst.ok(tst.n($$select 1 from public.players where id = 'b0000000-0000-4000-8000-000000000016'$$) = 0, 'H4.6 archived (removed) member no longer listed');

-- ---------------------------------------------------------------- summary
\echo
select 'HARDENING SUITE: ' || count(*) || ' checks passed' as summary from tst.results;
rollback;
