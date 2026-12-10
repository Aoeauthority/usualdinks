// Auth configuration and platform exposure checks (BD-TUD-003).
// Same targets and safeguards as tests/api/api_authz.mjs (TEST_TARGET=local|development).
// Sends no email: every request here is rejected before Auth would send one, or uses a
// pre-confirmed @example.test account.
import { randomUUID } from 'node:crypto';
import { TARGET, assertTarget, makeSql, createTestUser } from '../lib/test-users.mjs';

const API = process.env.API_URL;
const PUB = process.env.PUBLISHABLE_KEY || process.env.ANON_KEY;
const SECRET = process.env.SECRET_KEY || process.env.SERVICE_ROLE_KEY;
const DB = process.env.DB_URL;
if (!API || !PUB || !DB) throw new Error('API_URL, PUBLISHABLE_KEY and DB_URL are required');
assertTarget({ API, DB });
const sql = makeSql(DB);
let failed = 0, passed = 0;
const notRun = [];
function check(id, what, expected, actual, ok) {
  ok ? passed++ : failed++;
  console.log(`${ok ? 'PASS' : 'FAIL'} ${id} ${what} — expected ${expected}, got ${actual}`);
}
function skip(id, what, reason) { notRun.push(id); console.log(`NOT RUN ${id} ${what} — ${reason}`); }
const get = (path, h = {}) => fetch(API + path, { headers: { apikey: PUB, ...h } });
const post = (path, body, h = {}) => fetch(API + path, { method: 'POST', headers: { apikey: PUB, 'Content-Type': 'application/json', ...h }, body: JSON.stringify(body) });

// X1-X4: Auth settings as the public settings endpoint reports them.
const settings = await (await get('/auth/v1/settings')).json();
const enabled = Object.entries(settings.external ?? {}).filter(([, v]) => v === true).map(([k]) => k).sort();
check('X1', 'enabled sign-in providers', 'email only', enabled.join(',') || 'none', enabled.join(',') === 'email');
check('X2', 'anonymous sign-ins', 'disabled', settings.external?.anonymous_users, settings.external?.anonymous_users === false);
check('X3', 'email confirmation required before sign-in (mailer_autoconfirm)', 'false', settings.mailer_autoconfirm, settings.mailer_autoconfirm === false);
check('X4', 'SAML / SSO', 'disabled', settings.saml_enabled, settings.saml_enabled === false);

// X5: password policy (rejected before any account is created or email is sent).
for (const [id, pw, why] of [['X5a', 'Sh0rt', 'too short'], ['X5b', 'alllowercase-letters', 'no upper case or digit'], ['X5c', 'NoDigitsHereAtAll', 'no digit']]) {
  const r = await post('/auth/v1/signup', { email: `weak-${randomUUID().slice(0, 8)}@example.test`, password: pw });
  const j = await r.json().catch(() => ({}));
  check(id, `sign-up with weak password (${why})`, '422 weak_password', `${r.status} ${j.error_code ?? ''}`, r.status === 422 && j.error_code === 'weak_password');
}

// X6: session behaviour for a confirmed account: 1-hour access token + rotating refresh token.
const run = randomUUID().slice(0, 8);
const email = `session-${run}@example.test`, password = `Sx-${randomUUID()}A1`;
await createTestUser({ API, SECRET, sql }, { email, password, confirmed: true });
const tok = await (await post('/auth/v1/token?grant_type=password', { email, password })).json();
check('X6a', 'access token lifetime', '3600 s', tok.expires_in, tok.expires_in === 3600);
const ref1 = await post('/auth/v1/token?grant_type=refresh_token', { refresh_token: tok.refresh_token });
const tok2 = await ref1.json();
check('X6b', 'refresh token exchange issues a new refresh token', '200 + different token', `${ref1.status} ${tok2.refresh_token && tok2.refresh_token !== tok.refresh_token}`,
      ref1.status === 200 && !!tok2.refresh_token && tok2.refresh_token !== tok.refresh_token);
const out = await fetch(`${API}/auth/v1/logout?scope=global`, { method: 'POST', headers: { apikey: PUB, Authorization: `Bearer ${tok2.access_token}` } });
const after = await post('/auth/v1/token?grant_type=refresh_token', { refresh_token: tok2.refresh_token });
check('X6c', 'refresh token is dead after global sign-out', 'logout 204, refresh 4xx', `${out.status}, ${after.status}`, out.status === 204 && after.status >= 400 && after.status < 500);

// X7: Storage — no buckets exist, and anonymous callers cannot list or create any.
const hasStorage = sql(`select to_regclass('storage.buckets') is not null`) === 't';
if (hasStorage) {
  const n = sql('select count(*) from storage.buckets');
  check('X7a', 'storage buckets', '0', n, n === '0');
  const pol = sql(`select count(*) from pg_policies where schemaname = 'storage'`);
  check('X7b', 'storage RLS policies granting access', '0', pol, pol === '0');
  const r = await post('/storage/v1/bucket', { name: `x-${run}`, public: true }, PUB.startsWith('eyJ') ? { Authorization: `Bearer ${PUB}` } : {});
  if (r.status === 503 && TARGET === 'local') skip('X7c', 'anonymous bucket creation', 'storage API is not started in local runs; checked on the hosted project');
  else check('X7c', 'anonymous bucket creation', 'refused (4xx)', r.status, r.status >= 400 && r.status < 500);
} else {
  skip('X7', 'storage exposure', 'storage service is not running in this stack (local runs exclude it); checked on the hosted project');
}

// X8: Realtime — nothing is published.
const pub = sql(`select count(*) from pg_publication_tables where pubname = 'supabase_realtime'`);
check('X8', 'tables in the supabase_realtime publication', '0', pub, pub === '0');

// X9: GraphQL — the extension is absent, so /graphql/v1 has nothing to serve.
const gql = sql(`select count(*) from pg_extension where extname = 'pg_graphql'`);
check('X9', 'pg_graphql extension installed', '0 (removed by migration 0009 or in the dashboard)', gql, gql === '0');

// X10: the redirect allow-list can only be observed in an email link, so it is not tested here.
skip('X10', 'redirect URL allow-list', 'observable only in a sent email; verified by the owner manually (docs/BD-TUD-003/02_AUTHENTICATION_CONFIGURATION.md §5)');

console.log(`\nEXPOSURE (${TARGET}): ${passed} passed, ${failed} failed; ${notRun.length} not run`);
process.exit(failed ? 1 : 0);
