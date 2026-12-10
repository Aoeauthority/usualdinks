// Unit checks for contract/frontend (run with tsx from a scratch copy of the 001A frontend with the
// contract overlaid, same as tests/parity). No network: the Supabase client is faked.
import { resolveDataSource } from '@/data/dataSource';
import { assertPublicKey, readSupabaseConfig, ConfigError } from '@/lib/supabase';
import { createSupabaseRepository, mapSession, mapMatch, initialsOf, localParts } from '@/data/adapters/supabase';
import { DataError, toDataError } from '@/data/errors';

let pass = 0, fail = 0;
const ok = (c: boolean, label: string) => { if (c) { pass++; console.log(`PASS ${label}`); } else { fail++; console.log(`FAIL ${label}`); } };
const throws = (f: () => unknown, label: string, cls?: new (...a: never[]) => Error) => {
  try { f(); ok(false, label); } catch (e) { ok(!cls || e instanceof cls, label); }
};
const jwt = (payload: object) => `eyJhbGciOiJIUzI1NiJ9.${Buffer.from(JSON.stringify(payload)).toString('base64url')}.sig`;

// Demo mode separation
ok(resolveDataSource({ MODE: 'development', PROD: false }) === 'supabase', 'F1 default data source is supabase (real data)');
ok(resolveDataSource({ MODE: 'development', PROD: false, VITE_DATA_SOURCE: 'demo' }) === 'demo', 'F2 demo allowed only when explicitly requested in a dev build');
throws(() => resolveDataSource({ MODE: 'production', PROD: true, VITE_DATA_SOURCE: 'demo' }), 'F3 production build cannot enable demo mode');
throws(() => resolveDataSource({ MODE: 'preview', PROD: true, VITE_DATA_SOURCE: 'demo' }), 'F4 any PROD build (even custom mode) cannot enable demo mode');
throws(() => resolveDataSource({ VITE_DATA_SOURCE: 'mock' }), 'F5 unknown data source rejected');

// Credentials
throws(() => assertPublicKey('sb_secret_abc123'), 'F6 secret key refused in browser config', ConfigError);
throws(() => assertPublicKey(jwt({ role: 'service_role' })), 'F7 service_role JWT refused in browser config', ConfigError);
ok((() => { assertPublicKey(jwt({ role: 'anon' })); assertPublicKey('sb_publishable_x'); return true; })(), 'F8 anon/publishable keys accepted');
throws(() => readSupabaseConfig({}), 'F9 missing config is a ConfigError, not a silent fallback', ConfigError);
throws(() => readSupabaseConfig({ VITE_SUPABASE_URL: 'http://example.com', VITE_SUPABASE_PUBLISHABLE_KEY: 'sb_publishable_x' }), 'F10 non-https remote URL refused', ConfigError);

// Mapping
ok(initialsOf('Player Alpha') === 'PA' && initialsOf('Cher') === 'CH', 'F11 initials');
ok(JSON.stringify(localParts('2026-11-14T13:00:00Z', 'America/New_York')) === JSON.stringify({ date: '2026-11-14', time: '08:00' }), 'F12 session date/time shown in league time zone (EST)');
ok(localParts('2026-07-04T12:30:00Z', 'America/New_York').time === '08:30', 'F13 daylight saving handled (EDT)');
const base = { id: 's', title: 't', starts_at: '2026-11-14T13:00:00Z', start_time_tbd: false, planned_rounds: 3, play_style: 'rotating_partners',
  season: { name: '2026' }, venue: null, session_courts: [{ court_id: 'c1' }, { court_id: 'c2' }], session_registrations: [{ player_id: 'p1', status: 'registered' }, { player_id: 'p2', status: 'waitlisted' }] };
ok(mapSession({ ...base, status: 'cancelled' } as never, 'America/New_York') === null, 'F14 cancelled sessions omitted (no 001A status for them yet)');
const ms = mapSession({ ...base, status: 'scheduled' } as never, 'America/New_York')!;
ok(ms.status === 'upcoming' && ms.courts === 2 && ms.confirmedPlayerIds.join() === 'p1', 'F15 session mapping: status, courts, only registered players are confirmed');
const mm = mapMatch({ id: 'm', session_id: 's', round_number: 1, status: 'awaiting_confirmation', court: { label: 'Court 2' },
  match_participants: [{ player_id: 'a', side: 1 }, { player_id: 'b', side: 2 }], match_games: [] } as never)!;
ok(mm.status === 'in_progress' && mm.scoreA === 0 && mm.court === 2, 'F16 unconfirmed match is never mapped as final');

// Error handling: no silent fallback
ok(toDataError({ code: '42501' }, 'x').kind === 'unauthorized' && toDataError({ code: 'P0429' }, 'x').kind === 'rate_limited'
   && toDataError(new TypeError('Failed to fetch'), 'x').kind === 'network', 'F17 errors mapped to typed kinds');
const failing = { from: () => { const b: Record<string, unknown> = {}; for (const k of ['select', 'eq', 'order', 'abortSignal']) b[k] = () => b;
  b.maybeSingle = () => Promise.resolve({ data: null, error: { code: 'PGRST301', message: 'JWT expired' } }); return b; } };
await createSupabaseRepository(failing as never, { leagueSlug: 'usual-dinks' }).getClubData().then(
  (d) => ok(false, `F18 failing request must reject (got isDemo=${d.isDemo})`),
  (e) => ok(e instanceof DataError && e.kind === 'unauthorized', 'F18 failing request rejects with DataError, never returns demo data'));
const empty = { from: () => { const b: Record<string, unknown> = {}; for (const k of ['select', 'eq', 'order', 'abortSignal']) b[k] = () => b;
  b.maybeSingle = () => Promise.resolve({ data: null, error: null }); return b; } };
await createSupabaseRepository(empty as never, { leagueSlug: 'usual-dinks' }).getClubData().then(
  () => ok(false, 'F19 invisible league must reject'),
  (e) => ok(e instanceof DataError && e.kind === 'not_found', 'F19 members-only league invisible to visitor -> not_found (sign-in state), not demo data'));

console.log(`FRONTEND CONTRACT: ${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);
