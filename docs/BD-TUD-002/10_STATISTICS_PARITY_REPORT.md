# 10 · Statistics Parity Report

BD-TUD-002 · December 10, 2026 · Claude Code

## 1. Method

Identical data in three forms:

- **A.** 001A `src/lib/stats.ts` on the 001A mock data (what Readdy previews show today)
- **B.** The same 001A functions on data loaded from the seeded local database **through the new adapter**, signed in as a real member (proves the adapter mapping is lossless)
- **C.** The database views `v_season_standings`, `v_partnership_stats`, `v_head_to_head`

Compared: games, W, L, win %, PF, PA, average differential, standings rank and eligibility, partner breakdowns, opponent breakdowns, head-to-head, partnerships, min-games qualification and exact ties. Script: `tests/parity/parity_report.ts` (run by `tests/frontend-contract/run.sh`).

## 2. Result: 0 unexplained mismatches

| Comparison | Result |
|---|---|
| Adapter round-trip: 9 players, 4 sessions (dates, status, rounds, courts, RSVPs), 18 matches (teams, scores) | identical |
| Standings, 8 ranked players × (G, W, L, win %, PF, PA, avg diff, rank, eligible), A vs B vs C | identical |
| Partner breakdown rows | 56/56 identical |
| Opponent breakdown rows | 56/56 identical |
| Head-to-head "against", every pair that met | 56/56 identical |
| Partnerships (team totals) | 28/28 identical |
| Min-games qualification (raised to 10, everyone has 9) | 0 eligible in both |
| Players with no games (Player India) | excluded in both |

## 3. Intentional differences (not parity failures)

1. **Exact ties share a rank in the database.** For one 11-5 doubles match with min games 1, 001A ranks the four players `[1,2,3,4]` (teammates with identical records get different ranks, ordered by name). The database ranks them `[1,1,3,3]`. BD-TUD-002 adopts shared ranks per the MVP defaults. **Readdy/adapter follow-up:** update `computeStandings()` to assign equal ranks to exact ties (same win %, avg diff and games), or read ranks from `v_season_standings`. The demo dataset has no exact ties, which is why section 2 still matches 8/8.
2. **Where the minimum lives.** 001A reads `CLUB.standings.minGames` (a code constant). The database reads `leagues.standings_min_games` (organizer-configurable). Both are 3 today.
3. **Not provided by database views** (computed in the browser from adapter data, so identical by construction): the "together" record in `headToHead()`, streaks, longest win streak, trends, monthly performance, undefeated sessions, session standings.
4. **Stats privacy.** If a player hides their stats, the database views omit their personal stat rows for other members (H7.2); 001A has no such preference yet.

## 4. Run output (verbatim)

    # Statistics parity run
    Generated 2026-12-10T18:45:33.879Z against the local Supabase stack (seeded 001A dataset).
    
    ## 1. Adapter round-trip (mock data vs DB data loaded through contract/frontend adapter)
    - Players (slug, name, status, member since): mock 9, adapter 9 → match
    - Sessions (date, status, rounds, courts, season, RSVPs): match
    - Final matches (round, court, teams, scores): mock 18, adapter 18 → match
    - Known mapping differences: player ids are UUIDs (mock "p1".."p9"); session ids are UUIDs; skillRating is null (ratings deferred); the viewer account used for this run is excluded below because it is not in the mock data.
    
    ## 2. Standings (min games 3, win % then average point differential)
    | Player | 001A on mock (G W-L, win %, PF-PA, avg diff, rank) | 001A via adapter | DB view | Result |
    |---|---|---|---|---|
    | Player Alpha | 9 6-3, 66.7%, 90-69, 2.33, #1 | 9 6-3, #1 | 9 6-3, 66.7%, 90-69, 2.33, #1 | identical |
    | Player Charlie | 9 6-3, 66.7%, 92-73, 2.11, #2 | 9 6-3, #2 | 9 6-3, 66.7%, 92-73, 2.11, #2 | identical |
    | Player Bravo | 9 6-3, 66.7%, 79-77, 0.22, #3 | 9 6-3, #3 | 9 6-3, 66.7%, 79-77, 0.22, #3 | identical |
    | Player Golf | 9 5-4, 55.6%, 81-81, 0, #4 | 9 5-4, #4 | 9 5-4, 55.6%, 81-81, 0, #4 | identical |
    | Player Delta | 9 4-5, 44.4%, 86-86, 0, #5 | 9 4-5, #5 | 9 4-5, 44.4%, 86-86, 0, #5 | identical |
    | Player Foxtrot | 9 4-5, 44.4%, 82-88, -0.67, #6 | 9 4-5, #6 | 9 4-5, 44.4%, 82-88, -0.67, #6 | identical |
    | Player Hotel | 9 4-5, 44.4%, 77-89, -1.33, #7 | 9 4-5, #7 | 9 4-5, 44.4%, 77-89, -1.33, #7 | identical |
    | Player Echo | 9 1-8, 11.1%, 69-93, -2.67, #8 | 9 1-8, #8 | 9 1-8, 11.1%, 69-93, -2.67, #8 | identical |
    - Players with no final matches (Player India): 001A omits them; DB view has no row → match
    
    ## 3. Partners, opponents, head-to-head, partnerships
    - Partner breakdown rows (games, W, L, point diff): 56/56 identical
    - Opponent breakdown rows (games, W, L): 56/56 identical
    - Head-to-head "against" (games, W, L), every ordered pair that met: 56/56 identical
    - Partnerships (team totals: games, W, L, diff): 28/28 identical
    - Not provided by the DB views (computed in the browser from match data, so parity is by construction through the adapter): "together" record in headToHead(), streaks, longest win streak, trends, monthly performance, undefeated sessions, session standings.
    
    ## 4. Intentional differences
    - Exact ties: one 11-5 doubles match, min games 1. 001A computeStandings ranks [1,2,3,4] (sequential; teammates with identical records get different ranks by name). The DB view ranks the same data [1,1,3,3] (shared ranks; SQL check H16.1). **Intentional**: BD-TUD-002 adopts shared ranks for exact ties. 001A must be updated to match (see 10_STATISTICS_PARITY_REPORT.md).
    - Min-games qualification at 10 (everyone has 9): 001A eligible/ranked 0/0, DB 0/0 → match
    - Source of the minimum: 001A reads CLUB.standings.minGames (code constant); the DB reads leagues.standings_min_games (organizer-configurable). Both are 3 today.
    
    **Mismatches: 0**
