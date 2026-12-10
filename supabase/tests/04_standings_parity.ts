// Parity check: the 001A browser standings (src/lib/stats.ts computeStandings) vs the DB view
// v_season_standings, on the same demo dataset (seed/seed_dev_demo_league.sql).
// Run from a scratch dir containing copies of stats.ts and demoLeague.ts (type imports removed):
//   node --experimental-strip-types run.ts
// Result on 2026-12-10: all 8 rows identical (name, played, W, L, win %, avg diff, rank).
import { computeStandings } from './stats.ts';
import { demoPlayers, demoMatches, demoSessions } from './demo.ts';
for (const r of computeStandings(demoPlayers as any, demoMatches as any, demoSessions as any,
     { minGames: 3, primary: 'winPct', tiebreaker: 'avgDiff' })) {
  console.log([r.player.name, r.games, r.wins, r.losses, r.winPct?.toFixed(4), r.avgDiff?.toFixed(2), r.rank].join(' | '));
}
