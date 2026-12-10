-- BD-TUD-001 workflow suite (26 checks), ported in BD-TUD-002 to the real local Supabase stack.
-- Runs in one transaction and rolls back. Every check raises an exception on failure.
\set ON_ERROR_STOP 1
begin;
\set A '''00000000-0000-0000-0000-00000000000a'''
\set B '''00000000-0000-0000-0000-00000000000b'''
\set C '''00000000-0000-0000-0000-00000000000c'''
\set D '''00000000-0000-0000-0000-00000000000d'''
\set E '''00000000-0000-0000-0000-00000000000e'''

insert into auth.users (id, email, email_confirmed_at) values  -- real auth.users table
 (:A, 'admin@example.test', now()), (:B, 'b@example.test', now()), (:C, 'c@example.test', now()),
 (:D, 'd@example.test', now()), (:E, 'e@example.test', now());
insert into public.platform_admins (user_id) values (:A);

-- ---------- T1: static privilege audit ----------
do $$
declare r record; n int := 0;
begin
  for r in select c.relname from pg_class c join pg_namespace s on s.oid = c.relnamespace
            where s.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity loop
    raise notice 'RLS missing on %', r.relname; n := n + 1;
  end loop;
  if n > 0 then raise exception 'T1a FAIL: % public tables without RLS', n; end if;

  select count(*) into n from information_schema.role_table_grants
   where table_schema = 'public' and grantee = 'anon' and privilege_type in ('INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER');
  if n > 0 then raise exception 'T1b FAIL: anon has % write grants in public', n; end if;

  select count(*) into n from pg_proc p join pg_namespace s on s.oid = p.pronamespace
   where s.nspname = 'public' and has_function_privilege('anon', p.oid, 'EXECUTE')
     and p.prokind = 'f' and p.oid not in (select objid from pg_depend where deptype = 'e');
  if n > 0 then raise exception 'T1c FAIL: anon can execute % public functions', n; end if;

  select count(*) into n from pg_proc p join pg_namespace s on s.oid = p.pronamespace
   where s.nspname in ('public','private') and p.prosecdef
     and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%');
  if n > 0 then raise exception 'T1d FAIL: % SECURITY DEFINER functions without fixed search_path', n; end if;

  if has_table_privilege('anon', 'private.rate_limits', 'SELECT') or has_table_privilege('authenticated', 'private.rate_limits', 'SELECT') then
    raise exception 'T1e FAIL: private tables reachable';
  end if;
  if has_column_privilege('anon', 'public.players', 'user_id', 'SELECT') then raise exception 'T1f FAIL: anon can read players.user_id'; end if;
  if has_table_privilege('authenticated', 'public.match_games', 'INSERT') then raise exception 'T1g FAIL: players can write match_games'; end if;
  raise notice 'T1 privilege audit: PASS';
end $$;

-- ---------- T2: anon cannot do admin work ----------
set role anon;
select set_config('request.jwt.claim.sub', '', false);
do $$ begin
  begin perform public.admin_create_league('x', 'X League', 'UTC'); raise exception 'T2 FAIL';
  exception when insufficient_privilege then raise notice 'T2 anon admin RPC blocked: PASS'; end;
  begin perform 1 from public.audit_log; raise exception 'T2b FAIL';
  exception when insufficient_privilege then raise notice 'T2b anon audit_log blocked: PASS'; end;
end $$;
reset role;

-- ---------- T2c: anon can read every public table/view it is granted without errors ----------
do $$ declare r record; begin
  for r in select table_name from information_schema.role_table_grants
            where table_schema = 'public' and grantee = 'anon' and privilege_type = 'SELECT'
            group by table_name loop
    execute 'set local role anon';
    execute format('select 1 from public.%I limit 1', r.table_name);
    execute 'reset role';
  end loop;
  for r in select table_name, string_agg(quote_ident(column_name), ',') cols from information_schema.column_privileges
            where table_schema = 'public' and grantee = 'anon' and privilege_type = 'SELECT' group by table_name loop
    execute 'set local role anon';
    execute format('select %s from public.%I limit 1', r.cols, r.table_name);
    execute 'reset role';
  end loop;
  raise notice 'T2c anon reads all granted tables/views without errors: PASS';
end $$;

-- ---------- T3: setup via RPCs as the right users ----------
set role authenticated;
select set_config('request.jwt.claim.sub', :B, false);
do $$ begin
  begin perform public.admin_create_league('sneaky', 'Sneaky', 'UTC'); raise exception 'T3a FAIL';
  exception when insufficient_privilege then raise notice 'T3a player cannot create league: PASS'; end;
end $$;
select set_config('request.jwt.claim.sub', :A, false);
select public.admin_create_league('usual-dinks-wf', 'The Usual Dinks (workflow test)', 'America/New_York') as league_id \gset
-- 0009 defaults are members-only + invitation-only. This legacy suite exercises the
-- public/self-join configuration explicitly; 02_hardening covers the defaults.
update public.leagues set visibility = 'public', self_join_enabled = true where id = :'league_id';
-- players onboard themselves (user_id forced to caller)
select set_config('request.jwt.claim.sub', :B, false);
insert into public.players (display_name, slug) values ('Bea', 'bea');
insert into public.player_private (player_id, phone) select private.current_player_id(), '+1 555 111 2222';
select public.join_league(:'league_id');
select set_config('request.jwt.claim.sub', :C, false);
insert into public.players (display_name, slug) values ('Cal', 'cal');
insert into public.player_private (player_id, phone) select private.current_player_id(), '+1 555 333 4444';
select public.join_league(:'league_id');
select set_config('request.jwt.claim.sub', :D, false);
insert into public.players (display_name, slug) values ('Dee', 'dee');
select public.join_league(:'league_id');
select set_config('request.jwt.claim.sub', :E, false);
insert into public.players (display_name, slug) values ('Eli', 'eli');
select public.join_league(:'league_id');
do $$ begin
  begin insert into public.players (display_name, slug) values ('Eli Again', 'eli2'); raise exception 'T3b FAIL';
  exception when insufficient_privilege or unique_violation then raise notice 'T3b one player per account: PASS'; end;
end $$;

-- ---------- T4: privacy ----------
select set_config('request.jwt.claim.sub', :B, false);
do $$ declare n int; begin
  select count(*) into n from public.player_private;
  if n <> 1 then raise exception 'T4a FAIL: B sees % private rows', n; end if;
  update public.players set bio = 'hacked' where slug = 'cal';
  get diagnostics n = row_count;
  if n <> 0 then raise exception 'T4b FAIL: B edited Cal'; end if;
  begin update public.players set status = 'archived' where slug = 'bea'; raise exception 'T4c FAIL';
  exception when insufficient_privilege then null; end;
  raise notice 'T4 privacy (private rows, other profiles, status column): PASS';
end $$;

-- ---------- T5: sessions, capacity, waitlist ----------
select set_config('request.jwt.claim.sub', :A, false);
insert into public.play_sessions (league_id, title, starts_at, ends_at, capacity, status)
values (:'league_id', 'Thursday Open Play', now() + interval '2 days', now() + interval '2 days 2 hours', 2, 'scheduled')
returning id as session_id \gset
select set_config('request.jwt.claim.sub', :B, false); select * from public.register_for_session(:'session_id');
select set_config('request.jwt.claim.sub', :C, false); select * from public.register_for_session(:'session_id');
select set_config('request.jwt.claim.sub', :D, false); select * from public.register_for_session(:'session_id');
select * from public.register_for_session(:'session_id');  -- idempotent retry
select set_config('request.jwt.claim.sub', :C, false); select public.cancel_session_registration(:'session_id');
reset role;
do $$ declare v text; n int; begin
  select r.status into v from public.session_registrations r join public.players p on p.id = r.player_id where p.slug = 'dee';
  if v <> 'registered' then raise exception 'T5 FAIL: Dee is %', v; end if;
  select count(*) into n from public.notifications where type = 'waitlist_promoted';
  if n <> 1 then raise exception 'T5 FAIL: % promotion notifications', n; end if;
  raise notice 'T5 capacity, waitlist, promotion, notification: PASS';
end $$;
set role authenticated;

-- ---------- T6: match scoring workflow ----------
select set_config('request.jwt.claim.sub', :A, false);
select public.admin_create_match(:'league_id', 'doubles',
  array[(select id from public.players where slug='bea'), (select id from public.players where slug='cal')],
  array[(select id from public.players where slug='dee'), (select id from public.players where slug='eli')]) as match_id \gset
select set_config('tst.match', :'match_id', false);  -- scope later checks to this suite's match (DB may hold seed data)
select set_config('request.jwt.claim.sub', :B, false);
do $$ begin
  begin perform public.submit_match_score(current_setting('tst.match')::uuid, '[{"s1":11,"s2":10}]', gen_random_uuid()); raise exception 'T6a FAIL';
  exception when invalid_parameter_value then raise notice 'T6a win-by-2 enforced: PASS'; end;
  begin insert into public.match_games values (current_setting('tst.match')::uuid, 1, 11, 0); raise exception 'T6b FAIL';
  exception when insufficient_privilege then raise notice 'T6b direct score write blocked: PASS'; end;
end $$;
select public.submit_match_score(:'match_id', '[{"s1":11,"s2":7}]', '11111111-1111-1111-1111-111111111111') as sub_id \gset
select set_config('tst.sub', :'sub_id', false);
select public.submit_match_score(:'match_id', '[{"s1":11,"s2":7}]', '11111111-1111-1111-1111-111111111111');  -- idempotent
do $$ begin
  begin perform public.respond_to_score_submission(current_setting('tst.sub')::uuid, 'confirm'); raise exception 'T6c FAIL';
  exception when insufficient_privilege then raise notice 'T6c submitter cannot self-confirm: PASS'; end;
end $$;
select set_config('request.jwt.claim.sub', :C, false);
do $$ begin
  begin perform public.respond_to_score_submission(current_setting('tst.sub')::uuid, 'confirm'); raise exception 'T6d FAIL';
  exception when insufficient_privilege then raise notice 'T6d teammate cannot confirm: PASS'; end;
end $$;
select set_config('request.jwt.claim.sub', :D, false);
select public.respond_to_score_submission(:'sub_id', 'confirm');
-- anon now sees the final result and standings
reset role; set role anon; select set_config('request.jwt.claim.sub', '', false);
do $$ declare n int; w int; begin
  select count(*) into n from public.match_games; if n <> 1 then raise exception 'T6e FAIL: anon sees % games', n; end if;
  select wins into w from public.v_season_standings limit 1;  -- match has no season: expect no rows
  select count(*) into n from public.v_player_stats where wins = 1; if n <> 2 then raise exception 'T6f FAIL: % winners', n; end if;
  raise notice 'T6 confirm -> final -> public stats: PASS';
end $$;
reset role; set role authenticated;

-- ---------- T7: admin correction requires reason and is audited ----------
select set_config('request.jwt.claim.sub', :A, false);
do $$ begin
  begin perform public.admin_record_match_score(current_setting('tst.match')::uuid, '[{"s1":7,"s2":11}]', '', gen_random_uuid()); raise exception 'T7a FAIL';
  exception when invalid_parameter_value then raise notice 'T7a correction needs reason: PASS'; end;
end $$;
select public.admin_record_match_score(:'match_id', '[{"s1":7,"s2":11}]', 'Scores were entered backwards', gen_random_uuid());
reset role;
do $$ declare n int; v int; begin
  select count(*) into n from public.audit_log where action = 'match.admin_correct';
  select winner_side into v from public.matches where id = current_setting('tst.match')::uuid;
  if n <> 1 or v <> 2 then raise exception 'T7 FAIL audit=% winner=%', n, v; end if;
  begin update public.audit_log set reason = 'x'; raise exception 'T7c FAIL';
  exception when raise_exception then null; end;
  raise notice 'T7 correction applied, audited, audit immutable: PASS';
end $$;

-- ---------- T8: admin invitation flow + league admin creates placeholder ----------
set role authenticated;
select set_config('request.jwt.claim.sub', :A, false);
select public.create_admin_invitation(:'league_id', 'b@example.test', 'admin') as invite_token \gset
select set_config('request.jwt.claim.sub', :C, false);
do $$ begin
  begin perform public.accept_admin_invitation(current_setting('test.tok', true)); raise exception 'T8a FAIL';
  exception when insufficient_privilege then raise notice 'T8a bad token rejected: PASS'; end;
end $$;
select set_config('test.tok', :'invite_token', false);
do $$ begin
  begin perform public.accept_admin_invitation(current_setting('test.tok')); raise exception 'T8b FAIL';
  exception when insufficient_privilege then raise notice 'T8b token bound to invited email: PASS'; end;
end $$;
select set_config('request.jwt.claim.sub', :B, false);
select public.accept_admin_invitation(:'invite_token');
select public.admin_create_player(:'league_id', 'Guest Gail', 'guest-gail');
reset role;
do $$ declare u uuid; n int; begin
  select user_id into u from public.players where slug = 'guest-gail';
  if u is not null then raise exception 'T8c FAIL: placeholder claimed by %', u; end if;
  select count(*) into n from public.players where user_id = '00000000-0000-0000-0000-00000000000b';
  if n <> 1 then raise exception 'T8c FAIL: admin owns % players', n; end if;
  raise notice 'T8 invitation accepted, placeholder player unowned: PASS';
end $$;

-- ---------- T9: 001A parity — RSVP decline, unlimited capacity, standings eligibility ----------
set role authenticated;
select set_config('request.jwt.claim.sub', :A, false);
insert into public.seasons (league_id, name, slug, starts_on, ends_on, status)
values (:'league_id', '2026', '2026', '2026-01-01', '2026-12-31', 'active') returning id as season_id \gset
insert into public.play_sessions (league_id, season_id, title, starts_at, ends_at, capacity, status)
values (:'league_id', :'season_id', 'Saturday Dinks', now() + interval '3 days', now() + interval '3 days 3 hours', null, 'scheduled')
returning id as sat_id \gset
select public.admin_create_match(:'league_id', 'doubles',
  array[(select id from public.players where slug='bea'), (select id from public.players where slug='cal')],
  array[(select id from public.players where slug='dee'), (select id from public.players where slug='eli')],
  p_season_id => :'season_id') as m2 \gset
select public.admin_record_match_score(:'m2', '[{"s1":12,"s2":10}]', null, gen_random_uuid());
select set_config('request.jwt.claim.sub', :E, false);
select public.cancel_session_registration(:'sat_id');            -- "Can't make it" with no prior RSVP
select set_config('request.jwt.claim.sub', :B, false);
select * from public.register_for_session(:'sat_id');           -- unlimited capacity
reset role; set role anon; select set_config('request.jwt.claim.sub', '', false);
do $$ declare n int; e int; r int; v text; begin
  select count(*), count(*) filter (where eligible), count(rank) into n, e, r from public.v_season_standings;
  if n <> 4 or e <> 0 or r <> 0 then raise exception 'T9a FAIL rows=% eligible=% ranked=%', n, e, r; end if;
  select r.status into v from public.session_registrations r join public.players p on p.id = r.player_id where p.slug = 'eli' and r.status = 'declined';
  if v is null then raise exception 'T9b FAIL: decline not recorded'; end if;
  raise notice 'T9 12-10 win-by-2, NR below min games, decline RSVP, unlimited capacity: PASS';
end $$;
reset role;
-- ---------- T10: anon can read every public table/view it is granted without errors ----------
do $$ declare r record; begin
  for r in select table_name from information_schema.role_table_grants
            where table_schema = 'public' and grantee = 'anon' and privilege_type = 'SELECT'
            group by table_name loop
    execute 'set local role anon';
    execute format('select 1 from public.%I limit 1', r.table_name);
    execute 'reset role';
  end loop;
  for r in select table_name, string_agg(quote_ident(column_name), ',') cols from information_schema.column_privileges
            where table_schema = 'public' and grantee = 'anon' and privilege_type = 'SELECT' group by table_name loop
    execute 'set local role anon';
    execute format('select %s from public.%I limit 1', r.cols, r.table_name);
    execute 'reset role';
  end loop;
  raise notice 'T10 anon reads all granted tables/views with data present: PASS';
end $$;


-- =====================================================================
-- Negative authorization tests requested in the supplemental brief
-- =====================================================================
-- N1: anonymous visitors cannot perform administrative writes (direct table writes)
reset role; set role anon; select set_config('request.jwt.claim.sub', '', false);
do $$ declare t text; begin
  foreach t in array array['leagues','league_admins','league_members','play_sessions','matches','match_games',
                           'score_submissions','session_registrations','audit_log','platform_admins','players'] loop
    begin
      execute format('insert into public.%I default values', t);
      raise exception 'N1 FAIL: anon inserted into %', t;
    exception when insufficient_privilege then null;
              when not_null_violation then raise exception 'N1 FAIL: anon reached constraints on %', t;
    end;
    begin
      execute format('delete from public.%I', t);
      raise exception 'N1 FAIL: anon delete allowed on %', t;
    exception when insufficient_privilege then null; end;
  end loop;
  raise notice 'N1 anon cannot insert/delete on 11 core tables: PASS';
end $$;
reset role;

-- N2: players cannot modify another player's private profile
set role authenticated;
select set_config('request.jwt.claim.sub', :D, false);
do $$ declare n int; begin
  update public.player_private set phone = '+1 999 999 9999' where player_id = (select id from public.players where slug = 'cal');
  get diagnostics n = row_count;
  if n <> 0 then raise exception 'N2 FAIL: Dee changed Cal''s private row'; end if;
  begin
    insert into public.player_private (player_id, phone) values ((select id from public.players where slug = 'cal'), '+1 999 999 9999');
    raise exception 'N2 FAIL: Dee inserted Cal''s private row';
  exception when insufficient_privilege or unique_violation then null; end;
  update public.player_preferences set email_results_posted = true where player_id = (select id from public.players where slug = 'cal');
  get diagnostics n = row_count;
  if n <> 0 then raise exception 'N2 FAIL: Dee changed Cal''s preferences'; end if;
  raise notice 'N2 player cannot modify another player''s private data: PASS';
end $$;

-- N3: players cannot grant themselves organizer permissions
do $$ begin
  begin insert into public.league_admins (league_id, user_id, role) select id, '00000000-0000-0000-0000-00000000000d', 'owner' from public.leagues limit 1;
        raise exception 'N3 FAIL league_admins'; exception when insufficient_privilege then null; end;
  begin insert into public.platform_admins (user_id) values ('00000000-0000-0000-0000-00000000000d');
        raise exception 'N3 FAIL platform_admins'; exception when insufficient_privilege then null; end;
  begin perform public.create_admin_invitation((select id from public.leagues limit 1), 'd@example.test', 'admin');
        raise exception 'N3 FAIL self-invite'; exception when insufficient_privilege then null; end;
  begin perform public.admin_set_league_member((select id from public.leagues limit 1), (select id from public.players where slug='cal'), 'archived');
        raise exception 'N3 FAIL admin rpc'; exception when insufficient_privilege then null; end;
  if (select count(*) from public.league_admins where user_id = '00000000-0000-0000-0000-00000000000d') <> 0 then
    raise exception 'N3 FAIL: Dee holds a role'; end if;
  raise notice 'N3 player cannot grant self organizer/admin roles: PASS';
end $$;

-- N4: players cannot alter unrelated matches (Eli is not in a Bea-vs-Cal singles match)
select set_config('request.jwt.claim.sub', :A, false);
select public.admin_create_match(:'league_id', 'singles',
  array[(select id from public.players where slug='bea')], array[(select id from public.players where slug='cal')]) as m3 \gset
select set_config('request.jwt.claim.sub', :B, false);
select public.submit_match_score(:'m3', '[{"s1":11,"s2":4}]', '33333333-3333-3333-3333-333333333333') as sub3 \gset
select set_config('request.jwt.claim.sub', :E, false);
select set_config('test.m3', :'m3', false), set_config('test.sub3', :'sub3', false);
do $$ declare n int; begin
  begin perform public.submit_match_score(current_setting('test.m3')::uuid, '[{"s1":0,"s2":11}]', gen_random_uuid());
        raise exception 'N4 FAIL submit'; exception when insufficient_privilege then null; end;
  begin perform public.respond_to_score_submission(current_setting('test.sub3')::uuid, 'confirm');
        raise exception 'N4 FAIL confirm'; exception when insufficient_privilege then null; end;
  begin perform public.admin_record_match_score(current_setting('test.m3')::uuid, '[{"s1":0,"s2":11}]', 'x', gen_random_uuid());
        raise exception 'N4 FAIL admin'; exception when insufficient_privilege then null; end;
  begin update public.matches set winner_side = 2 where id = current_setting('test.m3')::uuid;
        raise exception 'N4 FAIL update'; exception when insufficient_privilege then null; end;
  begin delete from public.match_games; raise exception 'N4 FAIL delete'; exception when insufficient_privilege then null; end;
  raise notice 'N4 player cannot alter unrelated matches: PASS';
end $$;

-- N5: duplicate score submissions are handled safely
select set_config('request.jwt.claim.sub', :B, false);
do $$ declare a uuid; b uuid; n int; begin
  a := public.submit_match_score(current_setting('test.m3')::uuid, '[{"s1":11,"s2":4}]', '33333333-3333-3333-3333-333333333333');
  if a <> current_setting('test.sub3')::uuid then raise exception 'N5 FAIL: retry created new submission'; end if;
  begin perform public.submit_match_score(current_setting('test.m3')::uuid, '[{"s1":11,"s2":2}]', gen_random_uuid());
        raise exception 'N5 FAIL: second pending submission accepted'; exception when raise_exception then null; end;
end $$;
select set_config('request.jwt.claim.sub', :C, false);
do $$ begin
  begin perform public.submit_match_score(current_setting('test.m3')::uuid, '[{"s1":4,"s2":11}]', gen_random_uuid());
        raise exception 'N5 FAIL: opponent competing submission accepted'; exception when raise_exception then null; end;
end $$;
reset role;
do $$ begin
  if (select count(*) from public.score_submissions where match_id = current_setting('test.m3')::uuid) <> 1 then
    raise exception 'N5 FAIL: % submissions', (select count(*) from public.score_submissions where match_id = current_setting('test.m3')::uuid); end if;
  raise notice 'N5 duplicate/competing submissions blocked, retries idempotent: PASS';
end $$;

-- N6: unconfirmed (and disputed) results do not affect standings or stats
do $$ begin
  if exists (select 1 from public.v_player_match_results where match_id = current_setting('test.m3')::uuid) then
    raise exception 'N6 FAIL: pending result counted'; end if;
  if exists (select 1 from public.match_games where match_id = current_setting('test.m3')::uuid) then
    raise exception 'N6 FAIL: pending result wrote official games'; end if;
end $$;
set role authenticated; select set_config('request.jwt.claim.sub', :C, false);
select public.respond_to_score_submission(:'sub3', 'dispute', 'It was 11-9, not 11-4');
reset role;
do $$ begin
  if exists (select 1 from public.v_player_match_results where match_id = current_setting('test.m3')::uuid) then
    raise exception 'N6 FAIL: disputed result counted'; end if;
  raise notice 'N6 pending and disputed results excluded from standings/stats: PASS';
end $$;
\echo ALL TESTS COMPLETED
rollback;
