# 05 · Match Scoring, Standings and Ratings

## 1. Result workflow

```mermaid
stateDiagram-v2
  [*] --> scheduled: admin_create_match
  scheduled --> awaiting_confirmation: participant submit_match_score
  awaiting_confirmation --> final: opponent confirms
  awaiting_confirmation --> disputed: opponent disputes (reason required)
  disputed --> final: staff admin_record_match_score (reason required)
  awaiting_confirmation --> final: staff admin_record_match_score
  scheduled --> final: staff enters score directly
  final --> final: staff correction (reason required, version+1, audited)
  scheduled --> void: admin_void_match
  awaiting_confirmation --> void
  disputed --> void
  final --> void
```

| Question | Rule (implemented in migration 0006) |
|---|---|
| Who can submit? | Any participant in the match, or league staff (scorekeeper+) |
| Who confirms? | **Any one player on the opposing side.** Teammates and the submitter cannot confirm (tests T6c, T6d) |
| Duplicate submissions | (a) Retries with the same idempotency key return the original submission. (b) A partial unique index allows only one pending submission per match. (c) A match not in `scheduled` rejects new player submissions |
| Disputes | Dispute needs a reason. Match → `disputed`. League admins notified. Staff resolve with an official score + reason |
| Validation | Server-side against the match's **snapshotted** rules: game count fits best-of-N, winner reaches target, win-by-2 (or cap), no ties, no extra games after decided, scores 0–99 (test T6a) |
| Singles / doubles | `format` fixes 1 or 2 players per side. A player cannot appear twice. All must be active league members |
| Configurable rules | `{games_to_win, points_to_win, win_by, max_points}` at league level, overridable per season, snapshotted per match. Covers to-11 win-by-2, to-15, to-21, best-of-3, capped games |
| Historical corrections | Staff only. Reason mandatory. Prior submissions → `superseded`. New `admin_entered` submission. `matches.version`+1. Before/after in `audit_log`. Participants notified (test T7) |
| Unconfirmed results | MVP: show "awaiting confirmation" to participants and staff, and remind after 24h. **Decision for Shawn:** auto-finalize after N hours (e.g. 48h) via pg_cron, or require staff action |
| Rating recalculation | Standings are views, so no recalculation is needed. Ratings (Phase 5) replay from the corrected match forward (see §3) |
| Audit trail | `audit_log` for every staff action. `score_submissions` + `score_confirmations` keep the full player-side history |

Scores are only ever written by `private.apply_final_score`. Players have no INSERT/UPDATE grant on `matches` or `match_games` (test T6b).

## 2. Standings method

The 001A frontend already defines **provisional** club rules in `src/config/club.ts` (`standings: {minGames: 3, primary: 'winPct', tiebreaker: 'avgDiff'}`), marked "official standings rules TBD by the club". The backend **adopts them unchanged**, so server and browser agree:

1. Players with ≥ `standings_min_games` (3) matches are ranked. Others show **NR** below them.
2. Win percentage (wins ÷ matches played)
3. Average point differential per match
4. Matches played (more ranks higher)
5. Ranks are sequential (1, 2, 3…), matching 001A

`v_season_standings` implements exactly this (test T9). For the MVP the frontend can keep computing standings with `computeStandings()` from fetched matches. The view exists for parity checks and later performance. **Decision for Shawn/the club:** confirm these as the official rules.

Why this is suitable: in rotating-partner Saturday play, people play different numbers of matches, so raw wins reward attendance. Win % plus point differential is what most recreational ladders use and what players intuitively understand.

**Alternatives if the league's real format differs (decision for Shawn):**

| League format | Better method |
|---|---|
| Fixed doubles teams, round robin | Team standings by wins, then head-to-head, then point diff |
| Ladder / challenge | Position-swap ladder, no standings table |
| Points-per-match (e.g. 2 for win, 1 for close loss) | Add `points_rule` to scoring rules, change one view |

## 3. Ratings (Phase 5, deferred until approved)

**Recommendation: no rating in the MVP.** Ship standings first. Ratings change player behaviour and invite disputes, so they should be introduced deliberately.

When approved, the candidate is **Glicko-2**, per format (singles and doubles separately), per league, labeled **"Usual Dinks Rating (unofficial)"**.

| Method | Fit for a recreational group | Notes |
|---|---|---|
| Win % only | OK for standings, poor for matchmaking | Ignores opponent strength |
| Elo | Fair | Simple, but treats a newcomer's 3 games the same as a regular's 300 |
| **Glicko-2** | **Good** | Tracks uncertainty (deviation), so infrequent and new players move faster and are shown as provisional. Open, documented algorithm |
| TrueSkill | Good for doubles | Patent/licensing history and more complex. Not needed |
| DUPR | N/A | Official DUPR ratings need an authorised DUPR integration. **None exists. Do not use the name.** |

Doubles handling: team rating = average of partners. Each player is updated against the opposing team average, weighted equally.

Recalculation on correction: a service-role job deletes `rating_history` rows from the corrected match's `finalized_at` onward for that league and format, then replays in order. At local-league volume that takes seconds.

Display rules: show ratings only after ≥5 rated matches ("provisional" before that). Never show a rating as a skill level or compare it to DUPR/USA Pickleball levels.

## 4. Statistics delivered by views

| View | Gives |
|---|---|
| `v_player_match_results` | Per player per final match: won, points for/against, games won/lost |
| `v_season_standings` | Season/division table with rank |
| `v_player_stats` | Career totals by format (hidden if the player opted out of public stats) |
| `v_partnership_stats` | Doubles record with each partner |
| `v_head_to_head` | Record against each opponent |

The stats opt-out (`show_stats_publicly = false`) is enforced in the database. It does not remove a player from season standings, because standings must be complete. **Confirm with Shawn.**
