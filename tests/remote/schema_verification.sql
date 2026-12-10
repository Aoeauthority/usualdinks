-- Post-deployment schema verification (BD-TUD-003). Read-only: runs in a transaction that is
-- rolled back. Works on the local stack and on the remote development project.
--   psql "$DB_URL" -X -v ON_ERROR_STOP=1 -v expected_env=development -v expected_ref=<ref> -f tests/remote/schema_verification.sql
-- For local runs pass -v expected_env=local -v expected_ref=''.
\set ON_ERROR_STOP 1
begin;
create temp table v (id text, label text, ok boolean, detail text);
select set_config('tud.expected_env', :'expected_env', true), set_config('tud.expected_ref', :'expected_ref', true);

-- V1 migrations: exactly 0001-0007 and 0009, in order; the deferred ratings migration (0008) is absent.
insert into v select 'V1', 'migration history is exactly 0001-0007 + 0009',
  string_agg(version, ',' order by version) = '20261210000100,20261210000200,20261210000300,20261210000400,20261210000500,20261210000600,20261210000700,20261210000900',
  string_agg(version, ',' order by version) from supabase_migrations.schema_migrations;
insert into v select 'V2', 'deferred ratings objects are absent',
  to_regclass('public.player_ratings') is null and to_regclass('public.rating_history') is null,
  coalesce(to_regclass('public.player_ratings')::text, '-') || ' ' || coalesce(to_regclass('public.rating_history')::text, '-');

-- V3 tables: the 24 application tables exist in public, and nothing else does.
with expected(t) as (values ('platform_admins'),('audit_log'),('players'),('player_private'),('player_preferences'),('leagues'),
  ('league_admins'),('league_members'),('admin_invitations'),('venues'),('courts'),('seasons'),('divisions'),('play_sessions'),
  ('session_courts'),('session_registrations'),('notifications'),('teams'),('team_members'),('matches'),('match_participants'),
  ('match_games'),('score_submissions'),('score_confirmations')),
actual as (select c.relname t from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind in ('r', 'p'))
insert into v select 'V3', 'public tables = the 24 application tables',
  not exists (select t from expected except select t from actual) and not exists (select t from actual except select t from expected),
  'missing: ' || coalesce((select string_agg(t, ',') from (select t from expected except select t from actual) x), '-') ||
  '; unexpected: ' || coalesce((select string_agg(t, ',') from (select t from actual except select t from expected) y), '-');

-- V4 RLS on every public table; private tables are unreachable by every API role instead.
insert into v select 'V4', 'row level security enabled on every public table', count(*) = 0,
  coalesce(string_agg(c.relname, ','), 'all enabled')
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity;
insert into v select 'V4b', 'private tables grant nothing to anon/authenticated/service_role', count(*) = 0,
  coalesce(string_agg(c.relname || ':' || r, ','), 'no grants')
from pg_class c join pg_namespace n on n.oid = c.relnamespace, unnest(array['anon', 'authenticated', 'service_role']) r
where n.nspname = 'private' and c.relkind = 'r'
  and (has_table_privilege(r, c.oid, 'select') or has_table_privilege(r, c.oid, 'insert')
       or has_table_privilege(r, c.oid, 'update') or has_table_privilege(r, c.oid, 'delete'));

-- V5 anon can never write; nobody but the owner can TRUNCATE / add triggers / reference.
insert into v select 'V5', 'anon has no INSERT/UPDATE/DELETE/TRUNCATE on any public table', count(*) = 0, coalesce(string_agg(c.relname, ','), 'none')
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relkind = 'r'
  and (has_table_privilege('anon', c.oid, 'insert') or has_table_privilege('anon', c.oid, 'update')
       or has_table_privilege('anon', c.oid, 'delete') or has_table_privilege('anon', c.oid, 'truncate'));
insert into v select 'V6', 'authenticated has no TRUNCATE/TRIGGER/REFERENCES on any public table', count(*) = 0, coalesce(string_agg(c.relname, ','), 'none')
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relkind = 'r'
  and (has_table_privilege('authenticated', c.oid, 'truncate') or has_table_privilege('authenticated', c.oid, 'trigger')
       or has_table_privilege('authenticated', c.oid, 'references'));

-- V7 RPC permissions: anon may execute no public function; every SECURITY DEFINER function pins search_path.
insert into v select 'V7', 'anon can execute no public function', count(*) = 0, coalesce(string_agg(p.proname, ','), 'none')
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
  and p.oid not in (select objid from pg_depend where deptype = 'e');
insert into v select 'V8', 'every SECURITY DEFINER function in public/private sets search_path', count(*) = 0, coalesce(string_agg(p.proname, ','), 'none')
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname in ('public', 'private') and p.prosecdef
  and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%');
insert into v select 'V9', 'no arbitrary-SQL helper (exec/execute/run_sql/query) is exposed', count(*) = 0, coalesce(string_agg(p.proname, ','), 'none')
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public' and p.proname ~* '^(exec|execute|run_sql|sql|query|eval)(_|$)';

-- V10 views: the five statistics views exist and run with the caller's permissions.
insert into v select 'V10', 'statistics views exist with security_invoker=true',
  count(*) = 5 and bool_and(coalesce(c.reloptions::text, '') like '%security_invoker=true%'), string_agg(c.relname || '=' || coalesce(c.reloptions::text, 'none'), ', ')
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relkind = 'v'
  and c.relname in ('v_player_match_results', 'v_season_standings', 'v_player_stats', 'v_partnership_stats', 'v_head_to_head');

-- V11 verified-email enforcement: restrictive insert/update/delete policies on 13 tables.
insert into v select 'V11', 'verified-email restrictive policies (13 tables x insert/update/delete)',
  count(*) = 39 and bool_and(permissive = 'RESTRICTIVE'), count(*)::text || ' policies'
from pg_policies where schemaname = 'public' and policyname like '%\_verified\_%';
insert into v select 'V12', 'private.is_verified() and require_uid() exist', count(*) = 2, string_agg(proname, ',')
from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'private' and proname in ('is_verified', 'require_uid');

-- V13 cross-league isolation: same-league triggers on the five linking tables.
insert into v select 'V13', 'same-league triggers on matches, play_sessions, session_courts, teams, team_members',
  string_agg(distinct c.relname, ',' order by c.relname) = 'matches,play_sessions,session_courts,team_members,teams',
  string_agg(distinct c.relname, ',' order by c.relname)
from pg_trigger t join pg_class c on c.oid = t.tgrelid where not t.tgisinternal and t.tgfoid = 'private.enforce_same_league'::regproc;

-- V14 environment protection: marker present and correct; production marker trigger installed.
insert into v select 'V14', 'environment marker matches the expected environment and project',
  coalesce((select name || ':' || coalesce(project_ref, '') from private.environment), 'missing')
    = current_setting('tud.expected_env') || ':' || current_setting('tud.expected_ref'),
  coalesce((select name || ':' || coalesce(project_ref, '') from private.environment), 'missing');
insert into v select 'V15', 'environment marker is guarded by a trigger', count(*) >= 1, count(*)::text
from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'private' and c.relname = 'environment' and not t.tgisinternal;

-- V16 least privilege: the audit log cannot be truncated or rewritten.
insert into v select 'V16', 'audit_log append-only and truncate-blocking triggers', count(*) >= 2, string_agg(t.tgname, ',')
from pg_trigger t where t.tgrelid = 'public.audit_log'::regclass and not t.tgisinternal;

-- V17 constraints and indexes are all present (counts from the migrations as tested in CI).
insert into v select 'V17', 'foreign-key covering indexes from 0009 (9)', count(*) = 9, count(*)::text
from pg_indexes where schemaname = 'public' and indexname like '%\_fk\_idx';
insert into v select 'V18', 'every foreign key in public is validated', count(*) = 0, coalesce(string_agg(conname, ','), 'all validated')
from pg_constraint k join pg_namespace n on n.oid = k.connamespace where n.nspname = 'public' and k.contype = 'f' and not k.convalidated;

-- V19 platform exposure: no GraphQL extension, nothing published to Realtime.
insert into v select 'V19', 'pg_graphql not installed', count(*) = 0, count(*)::text from pg_extension where extname = 'pg_graphql';
insert into v select 'V20', 'no tables in the supabase_realtime publication', count(*) = 0, count(*)::text
from pg_publication_tables where pubname = 'supabase_realtime';

-- V21 data: only fictional @example.test accounts, plus at most 5 accounts the owner created for the
-- manual email checks (02_AUTHENTICATION_CONFIGURATION §5). A real club database would have more.
insert into v select 'V21', 'no real player accounts (@example.test fixtures + at most 5 owner test accounts)', count(*) <= 5,
  count(*)::text || ' non-@example.test accounts'
from auth.users where email is null or email not like '%@example.test';

select (case when ok then 'PASS ' else 'FAIL ' end) || id || ' ' || label || ' — ' || coalesce(detail, '') from v order by length(id), id;
select 'SCHEMA VERIFICATION: ' || count(*) filter (where ok) || ' passed, ' || count(*) filter (where not ok) || ' failed (of ' || count(*) || ')' from v;
do $$ begin if exists (select 1 from v where not ok) then raise exception 'schema verification failed'; end if; end $$;
rollback;
