// Pure, UI-independent statistics. Derived only from final match records.
import type { StandingsRules } from '@/config/club';
import type { Match, Player, Session } from '@/types/league';

export type Result = 'W' | 'L';

export interface PlayerGame {
  match: Match;
  date: string;
  partnerId: string;
  opponentIds: string[];
  pointsFor: number;
  pointsAgainst: number;
  result: Result;
}

export interface RecordSummary {
  games: number;
  wins: number;
  losses: number;
  winPct: number | null;
  pointsFor: number;
  pointsAgainst: number;
  diff: number;
  avgDiff: number | null;
}

export interface Streak { type: Result | null; count: number }

export interface PlayerStats extends RecordSummary {
  avgFor: number | null;
  avgAgainst: number | null;
  streak: Streak;
  longestWin: number;
  sessionsAttended: number;
}

export interface StandingRow extends PlayerStats { player: Player; rank: number | null; eligible: boolean }
export interface PairRow extends RecordSummary { otherId: string }
export interface PartnershipRow extends RecordSummary { ids: string[] }

export const MIN_TREND_SAMPLE = 5;

const dateMap = (sessions: Session[]) => new Map(sessions.map((s) => [s.id, s.date]));

export function sortedFinalMatches(matches: Match[], sessions: Session[]): Match[] {
  const d = dateMap(sessions);
  return matches
    .filter((m) => m.status === 'final')
    .sort((a, b) => (d.get(a.sessionId) ?? '').localeCompare(d.get(b.sessionId) ?? '') || a.round - b.round || a.court - b.court);
}

export function filterMatchesByDate(matches: Match[], sessions: Session[], from?: string, to?: string): Match[] {
  const d = dateMap(sessions);
  return matches.filter((m) => {
    const x = d.get(m.sessionId) ?? '';
    return (!from || x >= from) && (!to || x <= to);
  });
}

export function gamesForPlayer(pid: string, matches: Match[], sessions: Session[]): PlayerGame[] {
  const d = dateMap(sessions);
  return sortedFinalMatches(matches, sessions).flatMap((m) => {
    const onA = m.teamA.includes(pid);
    if (!onA && !m.teamB.includes(pid)) return [];
    const team = onA ? m.teamA : m.teamB;
    const pf = onA ? m.scoreA : m.scoreB;
    const pa = onA ? m.scoreB : m.scoreA;
    const game: PlayerGame = {
      match: m,
      date: d.get(m.sessionId) ?? '',
      partnerId: team.find((x) => x !== pid) ?? '',
      opponentIds: [...(onA ? m.teamB : m.teamA)],
      pointsFor: pf,
      pointsAgainst: pa,
      result: pf > pa ? 'W' : 'L',
    };
    return [game];
  });
}

export function summarize(games: PlayerGame[]): RecordSummary {
  const n = games.length;
  const wins = games.filter((g) => g.result === 'W').length;
  const pf = games.reduce((s, g) => s + g.pointsFor, 0);
  const pa = games.reduce((s, g) => s + g.pointsAgainst, 0);
  return { games: n, wins, losses: n - wins, winPct: n ? wins / n : null, pointsFor: pf, pointsAgainst: pa, diff: pf - pa, avgDiff: n ? (pf - pa) / n : null };
}

export function currentStreak(games: PlayerGame[]): Streak {
  if (!games.length) return { type: null, count: 0 };
  const last = games[games.length - 1].result;
  let count = 0;
  for (let i = games.length - 1; i >= 0 && games[i].result === last; i -= 1) count += 1;
  return { type: last, count };
}

export function longestWinStreak(games: PlayerGame[]): number {
  let best = 0;
  let run = 0;
  games.forEach((g) => {
    run = g.result === 'W' ? run + 1 : 0;
    best = Math.max(best, run);
  });
  return best;
}

export function statsFromGames(games: PlayerGame[]): PlayerStats {
  const s = summarize(games);
  return {
    ...s,
    avgFor: s.games ? s.pointsFor / s.games : null,
    avgAgainst: s.games ? s.pointsAgainst / s.games : null,
    streak: currentStreak(games),
    longestWin: longestWinStreak(games),
    sessionsAttended: new Set(games.map((g) => g.match.sessionId)).size,
  };
}

export function playerStats(pid: string, matches: Match[], sessions: Session[]): PlayerStats {
  return statsFromGames(gamesForPlayer(pid, matches, sessions));
}

export function computeStandings(players: Player[], matches: Match[], sessions: Session[], rules: StandingsRules): StandingRow[] {
  const rows: StandingRow[] = players
    .map((p) => {
      const st = playerStats(p.id, matches, sessions);
      return { ...st, player: p, rank: null, eligible: st.games >= rules.minGames };
    })
    .filter((r) => r.games > 0);
  const tb = (r: StandingRow) => {
    if (rules.tiebreaker === 'avgDiff') return r.avgDiff ?? 0;
    if (rules.tiebreaker === 'diff') return r.diff;
    return 0;
  };
  rows.sort((a, b) => Number(b.eligible) - Number(a.eligible) || (b.winPct ?? 0) - (a.winPct ?? 0) || tb(b) - tb(a) || b.games - a.games || a.player.name.localeCompare(b.player.name));
  let rank = 0;
  rows.forEach((r) => {
    if (r.eligible) {
      rank += 1;
      r.rank = rank;
    }
  });
  return rows;
}

function groupBy(games: PlayerGame[], keys: (g: PlayerGame) => string[]): PairRow[] {
  const map = new Map<string, PlayerGame[]>();
  games.forEach((g) => keys(g).forEach((k) => {
    if (k) map.set(k, [...(map.get(k) ?? []), g]);
  }));
  return [...map.entries()]
    .map(([otherId, gs]) => ({ otherId, ...summarize(gs) }))
    .sort((a, b) => b.games - a.games || (b.winPct ?? 0) - (a.winPct ?? 0));
}

export const partnerBreakdown = (games: PlayerGame[]) => groupBy(games, (g) => [g.partnerId]);
export const opponentBreakdown = (games: PlayerGame[]) => groupBy(games, (g) => g.opponentIds);

export function headToHead(a: string, b: string, matches: Match[], sessions: Session[]) {
  const games = gamesForPlayer(a, matches, sessions);
  const together = games.filter((g) => g.partnerId === b);
  const against = games.filter((g) => g.opponentIds.includes(b));
  const recent = games.filter((g) => g.partnerId === b || g.opponentIds.includes(b)).reverse().slice(0, 6);
  return { together: summarize(together), against: summarize(against), recent };
}

export function partnerships(matches: Match[], sessions: Session[]): PartnershipRow[] {
  const acc = new Map<string, { ids: string[]; g: number; w: number; pf: number; pa: number }>();
  const add = (team: string[], pf: number, pa: number) => {
    const ids = [...team].sort();
    const k = ids.join('|');
    const r = acc.get(k) ?? { ids, g: 0, w: 0, pf: 0, pa: 0 };
    r.g += 1;
    if (pf > pa) r.w += 1;
    r.pf += pf;
    r.pa += pa;
    acc.set(k, r);
  };
  sortedFinalMatches(matches, sessions).forEach((m) => {
    add(m.teamA, m.scoreA, m.scoreB);
    add(m.teamB, m.scoreB, m.scoreA);
  });
  return [...acc.values()].map((r) => ({
    ids: r.ids, games: r.g, wins: r.w, losses: r.g - r.w, winPct: r.w / r.g, pointsFor: r.pf, pointsAgainst: r.pa, diff: r.pf - r.pa, avgDiff: (r.pf - r.pa) / r.g,
  }));
}

export function trendSeries(games: PlayerGame[]) {
  let w = 0;
  let d = 0;
  return games.map((g, i) => {
    if (g.result === 'W') w += 1;
    d += g.pointsFor - g.pointsAgainst;
    return { game: i + 1, date: g.date, winPct: Math.round((w / (i + 1)) * 1000) / 10, cumDiff: d, margin: g.pointsFor - g.pointsAgainst };
  });
}

export function monthlyPerformance(games: PlayerGame[]) {
  const map = new Map<string, PlayerGame[]>();
  games.forEach((g) => {
    const k = g.date.slice(0, 7);
    map.set(k, [...(map.get(k) ?? []), g]);
  });
  return [...map.entries()].map(([month, gs]) => ({ month, ...summarize(gs) }));
}

export function undefeatedSessions(games: PlayerGame[]): number {
  const map = new Map<string, PlayerGame[]>();
  games.forEach((g) => map.set(g.match.sessionId, [...(map.get(g.match.sessionId) ?? []), g]));
  return [...map.values()].filter((gs) => gs.length > 0 && gs.every((g) => g.result === 'W')).length;
}

export function sessionStandings(sessionId: string, players: Player[], matches: Match[], sessions: Session[]) {
  return computeStandings(players, matches.filter((m) => m.sessionId === sessionId), sessions, { minGames: 0, primary: 'winPct', tiebreaker: 'avgDiff' });
}