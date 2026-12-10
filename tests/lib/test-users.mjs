// Shared helpers for tests that run against either the LOCAL stack or the remote DEVELOPMENT project.
//
// TEST_TARGET=local (default): the API must be loopback. Test users are created through the
//   local Auth admin API with the local secret key (as in BD-TUD-002).
// TEST_TARGET=development: the API must be https://<EXPECTED_REF>.supabase.co and the database URL
//   must name the same ref. No service-role/secret key is used or needed: test users are inserted
//   directly into auth.users over the development database connection (the same way the guarded
//   seed creates its accounts), then they sign in through the real Auth API with the publishable key.
//   Every user is @example.test, so no email is ever sent and the seed guard's "test accounts only"
//   rule keeps holding.
import { execFileSync } from 'node:child_process';

export const TARGET = process.env.TEST_TARGET || 'local';
if (!['local', 'development'].includes(TARGET)) throw new Error(`unknown TEST_TARGET ${TARGET}`);

export function assertTarget({ API, DB }) {
  const host = new URL(API).hostname;
  if (TARGET === 'local') {
    if (!['127.0.0.1', 'localhost', '::1', 'kong'].includes(host)) throw new Error(`refusing: TEST_TARGET=local but API is ${API}`);
    return;
  }
  const ref = process.env.EXPECTED_REF || '';
  if (!/^[a-z0-9]{20}$/.test(ref)) throw new Error('refusing: EXPECTED_REF (20-character project ref) is required for TEST_TARGET=development');
  if (host !== `${ref}.supabase.co`) throw new Error(`refusing: API host ${host} is not ${ref}.supabase.co`);
  if (!DB.includes(ref)) throw new Error('refusing: database URL does not name the expected project ref');
  const marker = execFileSync('psql', [DB, '-qAtX', '-c', "select name || ':' || coalesce(project_ref, '') from private.environment"], { encoding: 'utf8' }).trim();
  if (marker !== `development:${ref}`) throw new Error(`refusing: database marker is '${marker}', expected development:${ref}`);
}

export function makeSql(DB) {
  return (q) => execFileSync('psql', [DB, '-v', 'ON_ERROR_STOP=1', '-qAtX', '-c', q], { encoding: 'utf8' }).trim();
}

const lit = (s) => `'${String(s).replaceAll("'", "''")}'`;

// Creates one @example.test user and returns its id.
export async function createTestUser({ API, SECRET, sql }, { email, password, confirmed = true }) {
  if (!email.endsWith('@example.test')) throw new Error('test users must be @example.test');
  if (TARGET === 'local' && SECRET) {
    const r = await fetch(`${API}/auth/v1/admin/users`, {
      method: 'POST',
      headers: { apikey: SECRET, Authorization: `Bearer ${SECRET}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ email, password, email_confirm: confirmed }),
    });
    const j = await r.json();
    if (r.status !== 200) throw new Error(`admin create ${email}: ${r.status} ${JSON.stringify(j)}`);
    return j.id;
  }
  return sql(`
    with u as (
      insert into auth.users (id, instance_id, aud, role, email, encrypted_password, email_confirmed_at,
                              raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
                              confirmation_token, recovery_token, email_change_token_new, email_change,
                              email_change_token_current, reauthentication_token, phone_change, phone_change_token)
      values (gen_random_uuid(), '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', ${lit(email)},
              extensions.crypt(${lit(password)}, extensions.gen_salt('bf')), ${confirmed ? 'now()' : 'null'},
              '{"provider":"email","providers":["email"]}', '{}', now(), now(), '', '', '', '', '', '', '', '')
      returning id, email)
    , i as (
      insert into auth.identities (provider_id, user_id, identity_data, provider, created_at, updated_at)
      select id::text, id, jsonb_build_object('sub', id::text, 'email', email, 'email_verified', ${confirmed}), 'email', now(), now() from u)
    select id from u;`).split('\n').pop();
}

// Test fixtures cannot be deleted afterwards: audit_log is append-only (BD-TUD-002 hardening) and
// its foreign keys would have to be rewritten to delete a league or user. So every run tags what it
// creates (slug suffix / email contains the run id) and leaves it in the development database.
// This reports the run's footprint and confirms that the database still holds only test accounts.
export function runFootprint(sql, run) {
  if (!/^[a-z0-9-]{6,}$/.test(run)) throw new Error('bad run tag');
  const [leagues, users, nonTest] = sql(`select
      (select count(*) from public.leagues where slug like ${lit(`%-${run}`)}),
      (select count(*) from auth.users where email like ${lit(`%${run}%@example.test`)}),
      (select count(*) from auth.users where email is null or email not like '%@example.test')`).split('|').map(Number);
  return { leagues, users, nonTest };
}
