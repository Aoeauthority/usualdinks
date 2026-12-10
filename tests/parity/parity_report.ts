// Statistics parity: Prompt 001A browser statistics vs the BD-TUD-002 database, on identical data.
//
// Three sources are compared:
//   A. 001A stats.ts on the 001A mock data (what Readdy previews show today)
//   B. 001A stats.ts on data loaded from the seeded local DB THROUGH THE NEW ADAPTER
//      (proves the adapter mapping is lossless for statistics)
//   C. The database views (v_season_standings, v_partnership_stats, v_head_to_head)
//
// Run from a scratch copy of the 001A frontend with contract/frontend overlaid and tsx installed:
//   eval "$(supabase status -o env)"; npx tsx parity_report.ts > parity.md
// Requires a DB seeded with scripts/seed-dev.sh. TEST_TARGET=local (default) or development
// (remote dev project; see tests/lib/test-users.mjs for the safeguards and why no secret key is used).
import { randomUUID } from 'node:crypto';
// @ts-ignore -- plain JS helper copied next to this file by tests/frontend-contract/run.sh
import { TARGET, assertTarget, makeSql, createTestUser } from './test-users.mjs';
import { createClient } from '@supabase/supabase-js';
import { computeStandings, gamesForPlayer, partnerBreakdown, opponentBreakdown, partnerships, headToHead } from '@/lib/stats';
import { CLUB } from '@/config/club';
import { demoMatches, demoPlayers, demoSessions } from '@/mocks/demoLeague';
import { createSupabaseRepository } from '@/data/adapters/supabase';
import type { ClubData, Match, Player, Session } from '@/types/league';

const { API_URL, PUBLISHABLE_KEY, SECRET_KEY, DB_URL } = process.env as Record<string, string>;
assertTarget({ API: API_URL, DB: DB_URL });
const sql: (q: string) => string = makeSql(DB_URL);

let failures = 0;
const lines: string[] = [];
const out = (s = '') => lines.push(s);
function cmp(label: string, a: unknown, b: unknown) {
  const ok = JSON.stringify(a) === JSON.stringify(b);
  if (!ok) failures++;
  return ok ? 'match' : `**MISMATCH** ${JSON.stringify(a)} vs ${JSON.stringify(b)}`;
}
const r4 = (x: number | null) => (x === null ? null : Math.round(x * 10000) / 10000);
const r2 = (x: number | null) => (x === null ? null : Math.round(x * 100) / 100);

// ---- B: load through the adapter as a real signed-in member of the seeded league ----
const email = `parity-${randomUUID().slice(0, 8)}@example.test`;
const password = `P-${randomUUID()}`;
const viewerId: string = await createTestUser({ API: API_URL, SECRET: SECRET_KEY, sql }, { email, password, confirmed: true });
const viewerPlayer = randomUUID();
sql(`insert into public.players (id, user_id, display_name, slug, is_directory_visible) values ('${viewerPlayer}', '${viewerId}', 'Parity Viewer', 'parity-${viewerPlayer.slice(0, 8)}', false);
     insert into public.league_members (league_id, player_id) values ('00000000-0000-4000-c000-000000000001', '${viewerPlayer}');`);
const client = createClient(API_URL, PUBLISHABLE_KEY, { auth: { persistSession: false } });
const { error: signInError } = await client.auth.signInWithPassword({ email, password });
if (signInError) throw signInError;
const db: ClubData = await createSupabaseRepository(client, { leagueSlug: 'usual-dinks' }).getClubData();

// map mock ids <-> db ids via slug
const bySlug = new Map(db.players.map((p) => [p.slug, p.id]));
const idOf = (mockId: string) => bySlug.get(demoPlayers.find((p) => p.id === mockId)!.slug)!;
const nameOfDb = new Map(db.players.map((p) => [p.id, p.name]));

out('# Statistics parity run');
out(`Generated ${new Date().toISOString()} against the ${TARGET === 'local' ? 'local Supabase stack' : 'remote development project'} (seeded 001A dataset).`);
out();
out('## 1. Adapter round-trip (mock data vs DB data loaded through contract/frontend adapter)');
const dbClub = db.players.filter((p) => p.id !== viewerPlayer && !p.slug.startsWith('parity-'));
out(`- Players (slug, name, status, member since): mock ${demoPlayers.length}, adapter ${dbClub.length} → ${cmp('players', demoPlayers.map((p) => [p.slug, p.name, p.status, p.memberSince]).sort(), dbClub.map((p) => [p.slug, p.name, p.status, p.memberSince]).sort())}`);
const sessKey = (s: Session, map: (id: string) => string) => [s.date, s.status, s.rounds, s.courts, s.season, [...s.confirmedPlayerIds].map(map).sort()];
const dbSessions = [...db.sessions].sort((a, b) => a.date.localeCompare(b.date));
out(`- Sessions (date, status, rounds, courts, season, RSVPs): ${cmp('sessions', demoSessions.map((s) => sessKey(s, idOf)), dbSessions.map((s) => sessKey(s, (x) => x)))}`);
const mkey = (m: Match, map: (id: string) => string) => [m.round, m.court, m.teamA.map(map).sort(), m.teamB.map(map).sort(), m.scoreA, m.scoreB, m.status];
const sortM = (a: unknown[], b: unknown[]) => JSON.stringify(a).localeCompare(JSON.stringify(b));
out(`- Final matches (round, court, teams, scores): mock ${demoMatches.length}, adapter ${db.matches.length} → ${cmp('matches',
  demoMatches.map((m) => mkey(m, idOf)).sort(sortM), db.matches.map((m) => mkey(m, (x) => x)).sort(sortM))}`);
out('- Known mapping differences: player ids are UUIDs (mock "p1".."p9"); session ids are UUIDs; skillRating is null (ratings deferred); the viewer account used for this run is excluded below because it is not in the mock data.');
out();

// ---- standings: A vs B vs C ----
const rules = CLUB.standings;
const A = computeStandings(demoPlayers, demoMatches, demoSessions, rules);
const B = computeStandings(db.players.filter((p) => p.id !== viewerPlayer && !p.slug.startsWith('parity-')), db.matches, db.sessions, rules);
const C = JSON.parse(sql(`select coalesce(json_agg(row_to_json(v)), '[]') from public.v_season_standings v where season_id = '00000000-0000-4000-d000-000000000001'`)) as
  { player_id: string; played: number; wins: number; losses: number; win_pct: number; points_for: number; points_against: number; avg_diff: number; eligible: boolean; rank: number | null }[];
const cById = new Map(C.map((r) => [r.player_id, r]));
out('## 2. Standings (min games 3, win % then average point differential)');
out('| Player | 001A on mock (G W-L, win %, PF-PA, avg diff, rank) | 001A via adapter | DB view | Result |');
out('|---|---|---|---|---|');
for (const a of A) {
  const dbId = idOf(a.player.id);
  const b = B.find((r) => r.player.id === dbId)!;
  const c = cById.get(dbId)!;
  const fa = [a.games, a.wins, a.losses, r4(a.winPct), a.pointsFor, a.pointsAgainst, r2(a.avgDiff), a.rank, a.eligible];
  const fb = [b.games, b.wins, b.losses, r4(b.winPct), b.pointsFor, b.pointsAgainst, r2(b.avgDiff), b.rank, b.eligible];
  const fc = [c.played, c.wins, c.losses, Number(c.win_pct), c.points_for, c.points_against, Number(c.avg_diff), c.rank, c.eligible];
  const res = cmp(a.player.name, fa, fb) === 'match' && cmp(a.player.name, fa, fc) === 'match' ? 'identical' : '**DIFFERENT**';
  out(`| ${a.player.name} | ${a.games} ${a.wins}-${a.losses}, ${(a.winPct! * 100).toFixed(1)}%, ${a.pointsFor}-${a.pointsAgainst}, ${r2(a.avgDiff)}, #${a.rank} | ${b.games} ${b.wins}-${b.losses}, #${b.rank} | ${c.played} ${c.wins}-${c.losses}, ${(Number(c.win_pct) * 100).toFixed(1)}%, ${c.points_for}-${c.points_against}, ${c.avg_diff}, #${c.rank} | ${res} |`);
}
out(`- Players with no final matches (Player India): 001A omits them; DB view has no row → ${cmp('india', A.some((r) => r.player.slug === 'player-india'), C.some((r) => r.player_id === bySlug.get('player-india')))}`);
out();

// ---- partners and opponents per player ----
type Pair = { played: number; wins: number; losses: number; point_diff?: number };
const P = JSON.parse(sql(`select coalesce(json_agg(row_to_json(v)), '[]') from public.v_partnership_stats v`)) as ({ player_id: string; partner_id: string } & Pair)[];
const H = JSON.parse(sql(`select coalesce(json_agg(row_to_json(v)), '[]') from public.v_head_to_head v`)) as ({ player_id: string; opponent_id: string } & Pair)[];
let partnerRows = 0, oppRows = 0, partnerOk = 0, oppOk = 0, h2hOk = 0, h2hRows = 0;
for (const p of demoPlayers.filter((x) => x.status === 'active')) {
  const games = gamesForPlayer(p.id, demoMatches, demoSessions);
  for (const r of partnerBreakdown(games)) {
    partnerRows++;
    const d = P.find((x) => x.player_id === idOf(p.id) && x.partner_id === idOf(r.otherId));
    if (cmp('partner', [r.games, r.wins, r.losses, r.diff], d ? [d.played, d.wins, d.losses, d.point_diff] : null) === 'match') partnerOk++;
  }
  for (const r of opponentBreakdown(games)) {
    oppRows++;
    const d = H.find((x) => x.player_id === idOf(p.id) && x.opponent_id === idOf(r.otherId));
    if (cmp('opponent', [r.games, r.wins, r.losses], d ? [d.played, d.wins, d.losses] : null) === 'match') oppOk++;
  }
  for (const q of demoPlayers.filter((x) => x.status === 'active' && x.id !== p.id)) {
    const hh = headToHead(p.id, q.id, demoMatches, demoSessions).against;
    if (!hh.games) continue;
    h2hRows++;
    const d = H.find((x) => x.player_id === idOf(p.id) && x.opponent_id === idOf(q.id));
    if (cmp('h2h', [hh.games, hh.wins, hh.losses], d ? [d.played, d.wins, d.losses] : null) === 'match') h2hOk++;
  }
}
const pairs = partnerships(demoMatches, demoSessions);
let pairOk = 0;
for (const pr of pairs) {
  const [x, y] = pr.ids.map(idOf);
  const d = P.find((r) => r.player_id === x && r.partner_id === y);
  if (cmp('pair', [pr.games, pr.wins, pr.losses, pr.diff], d ? [d.played, d.wins, d.losses, d.point_diff] : null) === 'match') pairOk++;
}
out('## 3. Partners, opponents, head-to-head, partnerships');
out(`- Partner breakdown rows (games, W, L, point diff): ${partnerOk}/${partnerRows} identical`);
out(`- Opponent breakdown rows (games, W, L): ${oppOk}/${oppRows} identical`);
out(`- Head-to-head "against" (games, W, L), every ordered pair that met: ${h2hOk}/${h2hRows} identical`);
out(`- Partnerships (team totals: games, W, L, diff): ${pairOk}/${pairs.length} identical`);
out('- Not provided by the DB views (computed in the browser from match data, so parity is by construction through the adapter): "together" record in headToHead(), streaks, longest win streak, trends, monthly performance, undefeated sessions, session standings.');
out();

// ---- shared ties and min-games qualification (synthetic, intentional difference) ----
out('## 4. Intentional differences');
const tie: Player[] = ['a', 'b', 'c', 'd'].map((k) => ({ id: k, slug: k, name: `Tie ${k.toUpperCase()}`, nickname: null, initials: k, status: 'active', memberSince: '2026-01-01', skillRating: null, photoUrl: null }));
const tieSess: Session[] = [{ id: 's', date: '2026-01-01', startTime: null, location: null, courts: 1, rounds: 1, format: '', status: 'completed', season: '2026', confirmedPlayerIds: [] }];
const tieMatch: Match[] = [{ id: 'm', sessionId: 's', round: 1, court: 1, teamA: ['a', 'b'], teamB: ['c', 'd'], scoreA: 11, scoreB: 5, status: 'final' }];
const tieRanks = computeStandings(tie, tieMatch, tieSess, { ...rules, minGames: 1 }).map((r) => r.rank);
out(`- Exact ties: one 11-5 doubles match, min games 1. 001A computeStandings ranks ${JSON.stringify(tieRanks)} (sequential; teammates with identical records get different ranks by name). The DB view ranks the same data [1,1,3,3] (shared ranks; SQL check H16.1). **Intentional**: BD-TUD-002 adopts shared ranks for exact ties. 001A must be updated to match (see 10_STATISTICS_PARITY_REPORT.md).`);
const q10 = sql(`begin; update public.leagues set standings_min_games = 10 where id = '00000000-0000-4000-c000-000000000001';
  select count(*) filter (where eligible) || '/' || count(rank) from public.v_season_standings where season_id = '00000000-0000-4000-d000-000000000001'; rollback;`).split('\n').filter((l) => /\d+\/\d+/.test(l))[0];
const a10 = computeStandings(demoPlayers, demoMatches, demoSessions, { ...rules, minGames: 10 });
out(`- Min-games qualification at 10 (everyone has 9): 001A eligible/ranked ${a10.filter((r) => r.eligible).length}/${a10.filter((r) => r.rank !== null).length}, DB ${q10} → ${cmp('min10', `${a10.filter((r) => r.eligible).length}/${a10.filter((r) => r.rank !== null).length}`, q10)}`);
out('- Source of the minimum: 001A reads CLUB.standings.minGames (code constant); the DB reads leagues.standings_min_games (organizer-configurable). Both are 3 today.');
out();
out(`**Mismatches: ${failures}**`);
sql(`delete from public.league_members where player_id = '${viewerPlayer}'; delete from public.players where id = '${viewerPlayer}'; delete from auth.users where id = '${viewerId}';`);
console.log(lines.join('\n'));
process.exit(failures ? 1 : 0);
