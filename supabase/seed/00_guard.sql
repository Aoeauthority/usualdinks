-- Development seed guard. Included first by run_dev_seed.sql, inside the same transaction,
-- so a refusal aborts the whole seed with nothing written.
-- Checks (all must hold):
--   1. The runner declared a target explicitly (psql -v seed_target=local|development).
--   2. The database carries an environment marker (private.environment) for that same target.
--      A database marked 'production' can never be seeded (and that marker is permanent).
--   3. For 'development', the runner passed the expected project ref, it equals the marker's ref,
--      and it is on the allow-list below (changed only through a reviewed pull request).
--   4. No non-test accounts exist (every auth user is @example.test).
--   5. The database holds no league data yet (seed only into an empty, freshly migrated database).
do $$
declare
  -- Allow-list of remote DEVELOPMENT project refs. Empty until Shawn creates usual-dinks-dev
  -- and the ref is added here in a reviewed PR. Never add a production ref.
  v_allowed_refs text[] := array[]::text[];
  v_target text := nullif(current_setting('tud.seed_target', true), '');
  v_ref    text := nullif(current_setting('tud.expected_project_ref', true), '');
  v_env    record;
begin
  if v_target is null or v_target not in ('local', 'development') then
    raise exception 'seed refused: target must be declared as local or development (got %)', coalesce(v_target, 'nothing');
  end if;
  select name, project_ref into v_env from private.environment;
  if not found then
    raise exception 'seed refused: database has no environment marker (private.environment)';
  end if;
  if v_env.name = 'production' then
    raise exception 'seed refused: database is marked production';
  end if;
  if v_env.name <> v_target then
    raise exception 'seed refused: target % does not match database marker %', v_target, v_env.name;
  end if;
  if v_target = 'development' then
    if v_ref is null or v_ref <> v_env.project_ref then
      raise exception 'seed refused: expected project ref % does not match database marker %', coalesce(v_ref, 'none'), v_env.project_ref;
    end if;
    if not (v_ref = any (v_allowed_refs)) then
      raise exception 'seed refused: project ref % is not on the development allow-list', v_ref;
    end if;
  end if;
  if exists (select 1 from auth.users where email is null or email not like '%@example.test') then
    raise exception 'seed refused: database contains non-test accounts';
  end if;
  if exists (select 1 from public.leagues) then
    raise exception 'seed refused: database already contains league data (reset it first)';
  end if;
end $$;
