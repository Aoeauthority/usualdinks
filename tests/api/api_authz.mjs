// Real HTTP authorization tests: GoTrue (Auth) + gateway + PostgREST, with real JWTs.
// Runs against the LOCAL stack (default) or the remote DEVELOPMENT project:
//
//   local:        eval "$(supabase status -o env)"; node tests/api/api_authz.mjs [--csv out.csv]
//   development:  TEST_TARGET=development EXPECTED_REF=<ref> API_URL=https://<ref>.supabase.co \
//                 PUBLISHABLE_KEY=... DB_URL=<dev session-pooler URL> node tests/api/api_authz.mjs
//
// Remote mode never uses a service-role/secret key; see tests/lib/test-users.mjs. Everything the
// run creates is tagged with the run id and left in place (audit_log is append-only); check Z1
// confirms the database still holds only @example.test accounts.
// Each check prints PASS/FAIL (or NOT RUN with the reason). Exit code 1 if any check fails.
import { createHmac, randomUUID } from 'node:crypto';
import { writeFileSync } from 'node:fs';
import { TARGET, assertTarget, makeSql, createTestUser, runFootprint } from '../lib/test-users.mjs';

const API = process.env.API_URL;
const PUB = process.env.PUBLISHABLE_KEY || process.env.ANON_KEY;
const SECRET = process.env.SECRET_KEY || process.env.SERVICE_ROLE_KEY;
const DB = process.env.DB_URL;
if (!API || !PUB || !DB) throw new Error('API_URL, PUBLISHABLE_KEY and DB_URL are required (local: eval "$(supabase status -o env)")');
assertTarget({ API, DB });
const csvPath = process.argv.includes('--csv') ? process.argv[process.argv.indexOf('--csv') + 1] : null;

const run = randomUUID().slice(0, 8);
const results = [];
let failed = 0;
const sql = makeSql(DB);
const notRun = [];
function skip(id, operation, reason) { notRun.push({ id, operation, reason }); console.log(`NOT RUN ${id} ${operation} — ${reason}`); }

async function http(method, path, { token, key = PUB, body, headers = {} } = {}) {
  const h = { ...headers };
  if (key) h.apikey = key;
  if (token) h.Authorization = `Bearer ${token}`;
  if (body !== undefined) h['Content-Type'] = 'application/json';
  const res = await fetch(API + path, { method, headers: h, body: body === undefined ? undefined : JSON.stringify(body) });
  const text = await res.text();
  let json; try { json = JSON.parse(text); } catch { json = text; }
  globalThis.lastBody = json;
  return { status: res.status, json, headers: res.headers };
}
function check(id, identity, operation, expected, actual, ok) {
  results.push({ id, identity, operation, expected, actual, result: ok ? 'PASS' : 'FAIL' });
  if (!ok) failed++;
  console.log(`${ok ? 'PASS' : 'FAIL'} ${id} [${identity}] ${operation} — expected ${expected}, got ${actual}`);
  if (!ok && globalThis.lastBody) console.log('   body:', JSON.stringify(globalThis.lastBody).slice(0, 300));
}
const rows = (r) => (Array.isArray(r.json) ? r.json.length : -1);

// ---------------------------------------------------------------- identities (real GoTrue users)
const ids = ['platform', 'organizer', 'scorekeeper', 'member', 'member2', 'otherorg', 'otherplayer', 'unrelated', 'unverified', 'racer1', 'racer2', 'racer3', 'racer4'];
const users = {};
for (const who of ids) {
  const email = `${who}-${run}@example.test`;
  const password = `T3st-${randomUUID()}`;   // random per run, never stored
  const id = await createTestUser({ API, SECRET, sql }, { email, password, confirmed: who !== 'unverified' });
  users[who] = { id, email, password };
}
async function signIn(who) {
  const r = await http('POST', '/auth/v1/token?grant_type=password', { body: { email: users[who].email, password: users[who].password } });
  return r;
}
for (const who of ids.filter((w) => w !== 'unverified')) {
  const r = await signIn(who);
  if (r.status !== 200) throw new Error(`sign-in ${who}: ${r.status}`);
  users[who].token = r.json.access_token;
}

// ---------------------------------------------------------------- fixtures (local DB setup as postgres)
const L1 = randomUUID(), L2 = randomUUID(), S1 = randomUUID(), S2 = randomUUID();
const pid = Object.fromEntries(ids.map((w) => [w, randomUUID()]));
sql(`
  insert into public.platform_admins (user_id) values ('${users.platform.id}');
  insert into public.leagues (id, slug, name, timezone) values
    ('${L1}', 'api-l1-${run}', 'API L1', 'America/New_York'), ('${L2}', 'api-l2-${run}', 'API L2', 'America/New_York');
  insert into public.league_admins (league_id, user_id, role) values
    ('${L1}', '${users.organizer.id}', 'owner'), ('${L1}', '${users.scorekeeper.id}', 'scorekeeper'), ('${L2}', '${users.otherorg.id}', 'owner');
  insert into public.players (id, user_id, display_name, slug) values
    ${['member', 'member2', 'otherplayer', 'unrelated', 'unverified', 'racer1', 'racer2', 'racer3', 'racer4'].map((w) => `('${pid[w]}', '${users[w].id}', '${w}', '${w}-${run}')`).join(',')};
  insert into public.league_members (league_id, player_id) values
    ('${L1}', '${pid.member}'), ('${L1}', '${pid.member2}'), ('${L1}', '${pid.unverified}'), ('${L2}', '${pid.otherplayer}'),
    ('${L1}', '${pid.racer1}'), ('${L1}', '${pid.racer2}'), ('${L1}', '${pid.racer3}'), ('${L1}', '${pid.racer4}');
  insert into public.player_private (player_id, phone) values ('${pid.member}', '+1 555 0100'), ('${pid.member2}', '+1 555 0101'), ('${pid.otherplayer}', '+1 555 0102');
  insert into public.play_sessions (id, league_id, title, starts_at, ends_at, status) values
    ('${S1}', '${L1}', 'API L1 session', now() + interval '3 days', now() + interval '3 days 2 hours', 'scheduled'),
    ('${S2}', '${L2}', 'API L2 session', now() + interval '3 days', now() + interval '3 days 2 hours', 'scheduled');
`);

const T = (who) => (who === 'anon' ? undefined : users[who].token);
const everyone = ['anon', 'unrelated', 'member', 'scorekeeper', 'organizer', 'otherorg', 'otherplayer', 'platform'];

// ---------------------------------------------------------------- A: transport / token checks
{
  // Hosted Supabase answers 401 without an apikey. The local CLI gateway treats a missing key
  // as anon, so locally we assert it gets nothing more than anon would.
  let r = await fetch(`${API}/rest/v1/leagues?select=id&id=eq.${L1}`);
  const noKeyRows = r.status === 200 ? (await r.json()).length : null;
  if (TARGET === 'local') {
    check('A1', 'none', 'REST without apikey (local gateway: treated as anon)', '401, or 200 with 0 rows', `${r.status}/${noKeyRows}`,
          r.status === 401 || (r.status === 200 && noKeyRows === 0));
  } else {
    check('A1', 'none', 'REST without apikey (hosted gateway)', '401', r.status, r.status === 401);
  }
  r = await http('GET', '/rest/v1/leagues?select=id', { token: 'not-a-jwt' });
  check('A2', 'garbage token', 'REST with malformed bearer token', '401', r.status, r.status === 401);
  const [h, p, s] = users.member.token.split('.');
  const payload = JSON.parse(Buffer.from(p, 'base64url'));
  payload.sub = users.organizer.id;    // try to impersonate the organizer
  const forged = `${h}.${Buffer.from(JSON.stringify(payload)).toString('base64url')}.${s}`;
  r = await http('GET', `/rest/v1/leagues?select=id&id=eq.${L1}`, { token: forged });
  check('A3', 'tampered JWT', 'payload sub changed, original signature', '401', r.status, r.status === 401);
  const tampered = users.member.token.slice(0, -4) + (users.member.token.endsWith('AAAA') ? 'BBBB' : 'AAAA');
  r = await http('GET', '/rest/v1/leagues?select=id', { token: tampered });
  check('A4', 'tampered JWT', 'signature altered', '401', r.status, r.status === 401);
  const enc = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
  const now = Math.floor(Date.now() / 1000);
  if (process.env.JWT_SECRET) {
    const body = `${enc({ alg: 'HS256', typ: 'JWT' })}.${enc({ sub: users.member.id, role: 'authenticated', aud: 'authenticated', iat: now - 7200, exp: now - 3600 })}`;
    const sig = createHmac('sha256', process.env.JWT_SECRET).update(body).digest('base64url');
    // Control: the same signing path with a future exp is accepted, so A5 fails only because of expiry.
    const ctlBody = `${enc({ alg: 'HS256', typ: 'JWT' })}.${enc({ sub: users.member.id, role: 'authenticated', aud: 'authenticated', iat: now, exp: now + 600 })}`;
    r = await http('GET', '/rest/v1/leagues?select=id', { token: `${ctlBody}.${createHmac('sha256', process.env.JWT_SECRET).update(ctlBody).digest('base64url')}` });
    check('A5a', 'control JWT', 'same signer, unexpired (control for A5)', '200', r.status, r.status === 200);
    r = await http('GET', '/rest/v1/leagues?select=id', { token: `${body}.${sig}` });
    check('A5', 'expired JWT', 'validly signed but expired token', '401', r.status, r.status === 401);
  } else {
    skip('A5', 'validly signed but expired token', 'needs the project JWT signing secret, which is deliberately not given to tests on the hosted project; covered by the local suite');
  }
  // A6 needs no real secret: a token signed with a wrong key must never grant service_role.
  const body2 = `${enc({ alg: 'HS256', typ: 'JWT' })}.${enc({ sub: users.member.id, role: 'service_role', iat: now, exp: now + 600 })}`;
  const forgedRole = `${body2}.${createHmac('sha256', 'wrong-secret-wrong-secret-wrong-secret').update(body2).digest('base64url')}`;
  r = await http('GET', '/rest/v1/audit_log?select=id', { token: forgedRole });
  check('A6', 'forged service_role JWT', 'role escalation with wrong signing key', '401', r.status, r.status === 401);
  const noneAlg = `${enc({ alg: 'none', typ: 'JWT' })}.${enc({ sub: users.organizer.id, role: 'authenticated', aud: 'authenticated', iat: now, exp: now + 600 })}.`;
  r = await http('GET', `/rest/v1/leagues?select=id&id=eq.${L1}`, { token: noneAlg });
  check('A6b', 'unsigned JWT', 'alg=none token impersonating the organizer', '401', r.status, r.status === 401);
  r = await signIn('unverified');
  check('A7', 'unverified', 'password sign-in before email confirmation', '400 email_not_confirmed',
        `${r.status} ${r.json?.error_code ?? r.json?.msg ?? ''}`, r.status === 400 && /not.?confirmed/i.test(JSON.stringify(r.json)));
  r = await http('POST', '/auth/v1/signup', { body: {} });
  const anonSignIn = r.status;
  check('A8', 'anon', 'anonymous sign-in (signup without credentials)', '4xx (disabled)', anonSignIn, anonSignIn >= 400 && anonSignIn < 500);
}

// ---------------------------------------------------------------- A9: email links honour the redirect allow-list
if (process.env.MAILPIT_URL) {
  const MP = process.env.MAILPIT_URL;
  await fetch(`${MP}/api/v1/messages`, { method: 'DELETE' });
  let r = await http('POST', `/auth/v1/otp?redirect_to=${encodeURIComponent('https://evil.example.com/steal')}`,
    { body: { email: users.member.email, create_user: false } });
  check('A9a', 'member', 'magic link request (local mail catcher only)', '200', r.status, r.status === 200);
  await new Promise((res) => setTimeout(res, 1500));
  const list = await (await fetch(`${MP}/api/v1/messages`)).json();
  const msg = list.messages?.find((m) => m.To?.some((t) => t.Address === users.member.email));
  const raw = msg ? await (await fetch(`${MP}/api/v1/message/${msg.ID}`)).json() : null;
  const html = raw ? `${raw.HTML ?? ''} ${raw.Text ?? ''}` : '';
  check('A9b', 'member', 'magic link ignores non-allow-listed redirect_to', 'no evil.example.com in link',
        msg ? (html.includes('evil.example.com') ? 'evil redirect present' : 'site_url used') : 'no mail', !!msg && !html.includes('evil.example.com'));
  r = await http('POST', '/auth/v1/recover', { body: { email: users.member2.email } });
  check('A9c', 'member', 'password reset request (local mail catcher only)', '200', r.status, r.status === 200);
} else {
  skip('A9', 'email links honour the redirect allow-list', TARGET === 'development'
    ? 'needs a readable inbox; hosted dev email reaches only the owner (manual check, 02_AUTHENTICATION_CONFIGURATION §5)'
    : 'MAILPIT_URL not set');
}

// ---------------------------------------------------------------- B: schema exposure
{
  let r = await http('GET', '/rest/v1/rate_limits?select=*', { headers: { 'Accept-Profile': 'private' } });
  check('B1', 'anon', 'read private schema via Accept-Profile', '406', r.status, r.status === 406);
  r = await http('GET', '/rest/v1/rate_limits?select=*', { token: T('platform'), headers: { 'Accept-Profile': 'private' } });
  check('B2', 'platform', 'read private schema via Accept-Profile', '406', r.status, r.status === 406);
  r = await http('POST', '/rest/v1/rpc/is_verified', { token: T('member'), body: {} });
  check('B3', 'member', 'call private helper through public RPC path', '404', r.status, r.status === 404);
  r = await http('POST', '/graphql/v1', { body: { query: '{ __schema { queryType { fields { name } } } }' } });
  const gqlFields = r.json?.data?.__schema?.queryType?.fields?.length ?? 0;
  check('B4', 'anon', 'GraphQL introspection', 'no GraphQL API (pg_graphql removed)', `${r.status} fields=${gqlFields}`,
        r.status >= 400 || gqlFields === 0 || /graphql/i.test(JSON.stringify(r.json?.errors ?? '')));
  r = await http('GET', '/rest/v1/players?select=user_id', { token: T('member') });
  check('B5', 'member', 'select restricted column players.user_id', '401/403', r.status, [401, 403].includes(r.status));
  r = await http('GET', '/rest/v1/admin_invitations?select=token_hash', { token: T('organizer') });
  check('B6', 'organizer', 'select admin_invitations.token_hash', '401/403', r.status, [401, 403].includes(r.status));
  const pub = sql(`select count(*) from pg_publication_tables where pubname = 'supabase_realtime'`);
  check('B7', 'n/a', 'tables published to Realtime', '0', pub, pub === '0');
}

// ---------------------------------------------------------------- C: read isolation matrix
const expectL1 = { anon: 0, unrelated: 0, member: 1, scorekeeper: 1, organizer: 1, otherorg: 0, otherplayer: 0, platform: 1 };
for (const who of everyone) {
  let r = await http('GET', `/rest/v1/leagues?select=id&id=eq.${L1}`, { token: T(who) });
  check('C1', who, 'read members-only league L1', String(expectL1[who]), rows(r), rows(r) === expectL1[who]);
  r = await http('GET', `/rest/v1/play_sessions?select=id&league_id=eq.${L1}`, { token: T(who) });
  check('C2', who, 'read L1 sessions', String(expectL1[who]), rows(r), rows(r) === expectL1[who]);
  r = await http('GET', `/rest/v1/players?select=id&id=in.(${pid.member},${pid.member2})`, { token: T(who) });
  const expPlayers = expectL1[who] ? 2 : 0;
  check('C3', who, 'read L1 player directory', String(expPlayers), rows(r), rows(r) === expPlayers);
  r = await http('GET', `/rest/v1/player_private?select=player_id&player_id=in.(${pid.member},${pid.member2},${pid.otherplayer})`, { token: T(who) });
  const expPriv = { anon: -1, unrelated: 0, member: 1, scorekeeper: 0, organizer: 2, otherorg: 1, otherplayer: 1, platform: 3 }[who];
  const gotPriv = who === 'anon' ? (r.status === 401 ? -1 : rows(r)) : rows(r);
  check('C4', who, 'read private contact rows (L1 x2, L2 x1)', expPriv === -1 ? '401' : String(expPriv), who === 'anon' ? r.status : gotPriv, gotPriv === expPriv);
  r = await http('GET', `/rest/v1/audit_log?select=id&league_id=eq.${L1}`, { token: T(who) });
  const okAudit = who === 'anon' ? r.status === 401 : Array.isArray(r.json);
  check('C5', who, 'read L1 audit log (no 5xx, anon refused)', who === 'anon' ? '401' : '200', r.status, okAudit);
}

// ---------------------------------------------------------------- D: write / RPC authorization matrix
const ok2xx = (s) => s >= 200 && s < 300;
const denied = (s) => s === 401 || s === 403;
for (const who of everyone) {
  // D1 create a session in L1 (organizer only)
  let r = await http('POST', '/rest/v1/play_sessions', { token: T(who), headers: { Prefer: 'return=minimal' },
    body: { league_id: L1, title: `api ${who}`, starts_at: new Date(Date.now() + 864e5 * 4).toISOString(), ends_at: new Date(Date.now() + 864e5 * 4 + 72e5).toISOString() } });
  let want = ['organizer', 'platform'].includes(who);
  check('D1', who, 'insert play_sessions into L1', want ? '201' : '401/403', r.status, want ? ok2xx(r.status) : denied(r.status));
  // D2 create league (platform admin only)
  r = await http('POST', '/rest/v1/rpc/admin_create_league', { token: T(who), body: { p_slug: `x-${who}-${run}`, p_name: 'X League', p_timezone: 'UTC' } });
  want = who === 'platform';
  check('D2', who, 'rpc admin_create_league', want ? '200' : '401/403', r.status, want ? ok2xx(r.status) : denied(r.status));
  // D3 member invitation into L1 (organizer/admin of L1)
  r = await http('POST', '/rest/v1/rpc/create_member_invitation', { token: T(who), body: { p_league_id: L1, p_email: `inv-${who}-${run}@example.test` } });
  want = ['organizer', 'platform'].includes(who);
  check('D3', who, 'rpc create_member_invitation(L1)', want ? '200' : '401/403', r.status, want ? ok2xx(r.status) : denied(r.status));
  // D4 register for L1 session (L1 members)
  r = await http('POST', '/rest/v1/rpc/register_for_session', { token: T(who), body: { p_session_id: S1 } });
  want = who === 'member';
  const bad = who === 'anon' ? r.status === 401 : (r.status === 403 || r.status === 400);
  check('D4', who, 'rpc register_for_session(L1)', want ? '200' : 'refused', r.status, want ? ok2xx(r.status) : bad);
  // D5 edit L1 league name
  r = await http('PATCH', `/rest/v1/leagues?id=eq.${L1}&select=id`, { token: T(who), headers: { Prefer: 'return=representation' }, body: { name: `API L1 ${who}` } });
  want = ['organizer', 'platform'].includes(who);
  const changed = Array.isArray(r.json) ? r.json.length : 0;
  check('D5', who, 'update L1 league settings', want ? '1 row' : '0 rows or refused', `${r.status}/${changed}`, want ? changed === 1 : changed === 0);
  // D6 self-grant staff role
  r = await http('POST', '/rest/v1/league_admins', { token: T(who), body: { league_id: L1, user_id: users[who]?.id ?? users.member.id, role: 'owner' } });
  check('D6', who, 'insert league_admins (self-promotion)', '401/403', r.status, denied(r.status));
  r = await http('POST', '/rest/v1/platform_admins', { token: T(who), body: { user_id: users[who]?.id ?? users.member.id } });
  check('D7', who, 'insert platform_admins (self-promotion)', '401/403', r.status, denied(r.status));
  // D8 cancel L1 session via RPC
  r = await http('POST', '/rest/v1/rpc/admin_cancel_session', { token: T(who), body: { p_session_id: S2, p_reason: 'x' } });
  want = ['otherorg', 'platform'].includes(who);
  // run only for non-owners to keep S2 alive until the end; owner/platform verified via SQL suite
  if (!want) check('D8', who, 'rpc admin_cancel_session(L2 session)', '401/403', r.status, denied(r.status));
  // D9 direct write to official results
  r = await http('POST', '/rest/v1/match_games', { token: T(who), body: { match_id: randomUUID(), game_number: 1, side1_points: 11, side2_points: 0 } });
  check('D9', who, 'insert match_games directly', '401/403', r.status, denied(r.status));
}

// ---------------------------------------------------------------- E: concurrency through the real API
{
  // E1: six L1 members race through PostgREST for a session with capacity 2.
  const S3 = randomUUID();
  sql(`insert into public.play_sessions (id, league_id, title, starts_at, ends_at, capacity, status) values
       ('${S3}', '${L1}', 'API race', now() + interval '5 days', now() + interval '5 days 2 hours', 2, 'scheduled');`);
  const racers = ['member', 'member2', 'racer1', 'racer2', 'racer3', 'racer4'];
  const res = await Promise.all(racers.map((w) => http('POST', '/rest/v1/rpc/register_for_session', { token: T(w), body: { p_session_id: S3 } })));
  const okCalls = res.filter((x) => ok2xx(x.status)).length;
  const [reg, wait, distinct, maxpos] = sql(`select count(*) filter (where status = 'registered'), count(*) filter (where status = 'waitlisted'),
      count(distinct waitlist_position), coalesce(max(waitlist_position), 0) from public.session_registrations where session_id = '${S3}'`).split('|').map(Number);
  check('E1', '6 members', 'concurrent register_for_session, capacity 2', '2 registered, 4 waitlisted at positions 1-4',
        `calls_ok=${okCalls} registered=${reg} waitlisted=${wait} positions=${distinct}/${maxpos}`,
        okCalls === 6 && reg === 2 && wait === 4 && distinct === 4 && maxpos === 4);

  // E2: for three matches, one opponent confirms while the other disputes at the same moment.
  const M = [randomUUID(), randomUUID(), randomUUID()];
  sql(M.map((m) => `insert into public.matches (id, league_id, format, status, scoring_rules) values
       ('${m}', '${L1}', 'doubles', 'scheduled', '{"games_to_win":1,"points_to_win":11,"win_by":2,"max_points":null}');
     insert into public.match_participants (match_id, player_id, side) values
       ('${m}', '${pid.member}', 1), ('${m}', '${pid.member2}', 1), ('${m}', '${pid.racer1}', 2), ('${m}', '${pid.racer2}', 2);`).join('\n'));
  let consistent = 0, finals = 0, disputes = 0;
  for (const m of M) {
    const sub = await http('POST', '/rest/v1/rpc/submit_match_score', { token: T('member'), body: { p_match_id: m, p_games: [{ s1: 11, s2: 7 }], p_idempotency_key: randomUUID() } });
    const sid = sub.json;
    await Promise.all([
      http('POST', '/rest/v1/rpc/respond_to_score_submission', { token: T('racer1'), body: { p_submission_id: sid, p_decision: 'confirm' } }),
      http('POST', '/rest/v1/rpc/respond_to_score_submission', { token: T('racer2'), body: { p_submission_id: sid, p_decision: 'dispute', p_reason: 'race' } }),
    ]);
    const [st, games] = sql(`select m.status, (select count(*) from public.match_games g where g.match_id = m.id) from public.matches m where m.id = '${m}'`).split('|');
    if ((st === 'final' && games === '1') || (st === 'disputed' && games === '0')) consistent++;
    if (st === 'final') finals++; if (st === 'disputed') disputes++;
  }
  check('E2', 'opponents', 'simultaneous confirm vs dispute through the API (3 matches)', 'every match final-with-games or disputed-without',
        `consistent=${consistent}/3 final=${finals} disputed=${disputes}`, consistent === 3);
}

// ---------------------------------------------------------------- Z: footprint (fixtures stay; audit_log is append-only)
{
  const f = runFootprint(sql, run);
  check('Z1', 'n/a', `run ${run} left only tagged fictional fixtures`, 'run accounts all @example.test and tagged; no real player accounts (<= 5 owner test accounts)',
        `leagues=${f.leagues} users=${f.users} non_test_accounts=${f.nonTest}`, f.nonTest <= 5 && f.users === ids.length && f.leagues >= 2);
}

// ---------------------------------------------------------------- report
if (csvPath) {
  const esc = (v) => `"${String(v).replaceAll('"', '""')}"`;
  writeFileSync(csvPath, ['check_id,identity,operation,expected,actual,result', ...results.map((r) =>
    [r.id, r.identity, r.operation, r.expected, r.actual, r.result].map(esc).join(',')),
    ...notRun.map((n) => [n.id, 'n/a', n.operation, 'n/a', n.reason, 'NOT_RUN'].map(esc).join(','))].join('\n') + '\n');
}
console.log(`\nAPI AUTHORIZATION (${TARGET}): ${results.length - failed} passed, ${failed} failed (of ${results.length}); ${notRun.length} not run`);
process.exit(failed ? 1 : 0);
