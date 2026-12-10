# The Usual Dinks — Frontend ↔ Backend Integration Contract

Companion to `docs/handoff-001a.md`. This document lists **every frontend surface that currently
depends on fictional sample data**, what it reads, what it would need to write, and what
authentication it requires.

Scope: description only. **No tables have been created, no Supabase project exists, and this file
intentionally contains no DDL.** Prompt 001B owns the schema design.

---

## 1. Single data origin

Every data-driven screen pulls from the same call:

```ts
// src/data/repository.ts
export function getClubData(): ClubData   // { players, sessions, matches, isDemo }
```

consumed once per page through `src/hooks/useClubData()`:

```ts
{ ...ClubData, playersById, sessionsById, upcoming, completed, nextSession, latestSession }
```

Consequences that shape the backend integration:

- The whole dataset is loaded for **every** page. There is no query parameterisation today.
- Derived values (`nextSession`, `latestSession`, standings, streaks) are computed in the browser.
- A backend adapter can replace `getClubData()` alone and every page keeps working, **provided the
  returned objects satisfy the `Player` / `Session` / `Match` shapes** in `src/types/league.ts`.
- That synchronous, in-memory shape is the main thing worth changing: real queries are async, so
  `useClubData` will need a loading/error state and pages will need those states rendered. This is
  the single largest frontend change 001B implies.

---

## 2. Entity-level field requirements (what the UI actually needs)

Minimum fields the backend must supply for the existing UI to render without code changes.

### Player — public projection

| Field | Used by |
|---|---|
| `id` | everywhere as key and relation |
| `slug` | `/players/:slug` routing, all player links |
| `name` | tables, cards, match descriptions |
| `nickname` | profile header |
| `initials` | avatar fallback |
| `status` (`active`/`inactive`/`guest`) | directory filter, status badges, active-player count |
| `memberSince` | profile header ("Member since …") |
| `skillRating` or null | profile header, explicitly labelled "self-reported" |
| `photoUrl` or null | avatar |

**Must never appear in a public payload:** email, phone, address, date of birth, emergency contact,
account id, auth metadata, private notes, payment data.

### Session — public projection

`id`, `date`, `startTime` (nullable), `location` (nullable), `courts` (nullable), `rounds`
(nullable), `format`, `status`, `season`, plus the confirmed participant ids.

Rendering rules already implemented: null start time → "To be announced", null location → "To be
confirmed", null courts → "Not configured". The backend can keep these nullable; the UI is honest
about missing values.

### Match — public projection

`id`, `sessionId`, `round`, `court`, `teamA[]`, `teamB[]`, `scoreA`, `scoreB`, `status`.

The UI assumes four players per match (two per team). It does not currently validate that
assumption; the backend must.

### Season

Only a string label is consumed. Seasons are not entities in the frontend. A real `seasons` table
would need to project `seasonLabel` onto sessions (or the session DTO includes the label).

---

## 3. Page-by-page dependency map

Legend — **Auth:** Public (no account), Player (signed-in member), Organizer (elevated).

| Route | Page file | Currently depends on | Data actually consumed | Reads needed | Writes needed | Auth |
|---|---|---|---|---|---|---|
| `/` | `pages/home/page.tsx` → `Hero`, `ClubOverview`, `LatestResults`, `SpotlightAbout` | all 3 demo arrays | next session + its confirmed players; count of active players; count of final matches; count of completed sessions; sum of all points; standings rows (top 6); latest completed session with its matches and session standings; completed-session count for the spotlight gate | sessions (next + latest completed), players, matches for the relevant sessions, standings aggregate | none | Public |
| `/schedule` | `pages/schedule/page.tsx` → `CalendarView` | sessions + players | all sessions split into upcoming/completed; player lookup for confirmed avatars; sessions grouped by month for the calendar | sessions (all, or by status range), players referenced | **RSVP** (see §4) | Public read; Player to write RSVP |
| `/sessions/:id` | `pages/session-detail/page.tsx` | sessions + matches + players | session record; all matches for the session ordered by round then court; confirmed players; byes per round (**derived**, not stored); per-session standings | session by id, matches by session, players by id set | none (future: organizer score entry, court assignment, bye assignment) | Public read; Organizer for any write |
| `/players` | `pages/players/page.tsx` → `PlayerCard` | players + sessions + matches | all players filtered by status/name; per-player record and rank within the selected season; seasons list | players (public projection), seasons, matches/sessions for aggregate | none | Public |
| `/players/:slug` | `pages/player-profile/page.tsx` → `ProfileTabs` | players + sessions + matches | player by slug; every game they played (results, margins, dates, partners, opponents); league rank; partner and opponent breakdowns; monthly and cumulative trends; personal records | player by slug, that player's matches (or a precomputed stats endpoint) | none | Public (profile indexing disabled by default; no private fields) |
| `/standings` | `pages/standings/page.tsx` → `LeaderboardTable` | players + sessions + matches | final matches filtered by: current season / all-time / last 30 / last 90 / single session / custom date range; standings rows within selected `minGames` | matches joined to session date and season; players | none | Public |
| `/stats` | `pages/stats/page.tsx` → `HeadToHead`, `Chemistry`, `RecordsTrends` | players + sessions + matches | H2H between two selected players (as partners and as opponents, plus recent meetings); partnership aggregates with a minimum-games filter; per-player record against each opponent; club records (most wins, best eligible %, longest streak, most matches, best avg diff, most sessions, undefeated sessions); club-wide trend series | full match history + players (or a dedicated aggregate endpoint) | none | Public |
| `/matches` | `pages/matches/page.tsx` → `MatchCard` | matches + sessions + players | final matches filtered by player, partner, opponent, session, season, date range, result | matches (filtered), sessions (dates/season), players | none | Public |
| `/dashboard` | `pages/dashboard/page.tsx` → `LiveSession` | all 3 demo arrays | **the signed-in player's own** next session and RSVP state; their record and rank; recent results with partners; trend; recent partners/opponents; notification preferences; during an active session: current court, partner, opponents, bye status, next round, score entry, live standings | own player record, own matches, sessions, attendance, notification prefs, active round assignment | notification preferences; score submission (when authorised); RSVP | **Player** (currently faked with `players[0]`) |
| `/about` | `pages/about/page.tsx` | `CLUB` config only | static club copy; contact section is a placeholder | none | none | Public |
| `/privacy`, `/terms` | `pages/legal/page.tsx` | none | static draft copy | none | none | Public |
| `/profile`, `/settings`, `/sign-in` | `pages/account/page.tsx` | none | static "coming soon" | none | none (future: profile edit, auth) | **Player** once built |
| `*` | `pages/NotFound.tsx` | none | static | none | none | Public |

---

## 4. Required write operations (none exist today)

Nothing is persisted anywhere. These are the writes the existing UI implies, in priority order.

### 4.1 RSVP — `/schedule`, `/sessions/:id`

- **UI today:** `SessionCard` keeps `rsvp: 'none' | 'in' | 'out'` in local `useState`; it resets on
  navigation. Visible note: "Demo only — RSVP is not saved until accounts are enabled."
- **Needed:** upsert one attendance row per (session, player) with a response value, then reflect the
  saved value back on load.
- **Auth:** Player. A signed-in user may only write their own row.
- **Notes:** the brief separates *response* (invited / attending / maybe / not attending) from
  *actual attendance* (checked in / withdrawn). The frontend currently models neither, so the DTO
  will need both an RSVP value and an attendance state.
- **Empty-state behaviour:** when `confirmedPlayerIds` is empty the UI shows "No RSVPs yet"; counts
  derive from that array, so the read model must expose the confirmed set.

### 4.2 Score submission — `/dashboard` (active session)

- **UI today:** `LiveSession` renders `−` / `+` steppers and a "Submit score" button, all `disabled`,
  with the note "Score entry is a design preview."
- **Needed:** submit `scoreA` / `scoreB` for a specific match; server must validate the scoring
  target, prevent duplicate submissions, and keep the current result if it was already verified.
- **Auth:** Player, and only for a match they participated in — or Organizer for any match.
- **Data gap:** `Match` has no version/verification/updatedAt fields, so conflict handling has to be
  designed server-side and reflected in the DTO.

### 4.3 Notification preferences — `/dashboard`

- Three checkboxes exist ("Session reminders", "Court assignments published", "Results posted"),
  all `disabled`, with "Email notifications are not active yet."
- **Needed:** read + write per-player preference flags. Nothing should actually send yet.

### 4.4 Session / round / match management — `/sessions/:id` (future, 001B)

Not present in the UI; listed so the contract anticipates it: create session, set participants,
assign courts and byes, record and correct scores, finalise a session. All Organizer-only. The
frontend currently only *displays* assignment results, so this is net-new UI plus net-new writes.

---

## 5. Component-level dependency map

| Component | File | Data it needs | Notes |
|---|---|---|---|
| `SessionCard` | `components/feature/SessionCard.tsx` | one `Session` + `Map<playerId, Player>` | RSVP is local state; renders "To be announced"/"To be confirmed" for nulls; shows up to 10 avatars |
| `LeaderboardTable` | `components/feature/LeaderboardTable.tsx` | `StandingRow[]` (view model, not raw rows) | Client-side column sorting; compact variant hides `PF`, `PA`, `Avg +/-`, `Streak` |
| `MatchCard` | `components/feature/MatchCard.tsx` | one `Match` + `playersById` (+ optional date, highlight id) | Expects 2v2 and a final score |
| `PlayerCard` | `components/feature/PlayerCard.tsx` | `Player` + `PlayerStats` + optional rank | Rank `null` renders "—" |
| `PairTable` | `components/feature/PairTable.tsx` | `PairRow[]` + `playersById` | Used for partners, opponents and toughest opponents |
| `TrendChart` | `components/feature/TrendChart.tsx` | array of `{ label, value }` series | Recharts; no data fetching |
| `CalendarView` | `pages/schedule/components/CalendarView.tsx` | `Session[]` | Month grid built client-side |
| `ProfileTabs` | `pages/player-profile/components/ProfileTabs.tsx` | `Player` + `PlayerGame[]` + `PlayerStats` + `playersById` | Six tabs; shows a small-sample warning below 5 games |
| `LiveSession` | `pages/dashboard/components/LiveSession.tsx` | current match, next match, `playersById`, live standings | Entirely simulated; all controls disabled |
| `Header` / `MobileTabBar` / `Footer` | `components/feature/*` | `CLUB` config only | No user identity; "Sign In" is a static link |
| `Layout` | `components/feature/Layout.tsx` | `CLUB.demoMode` | Shows the demonstration banner |

---

## 6. Statistics: source and calculation method

All statistics are computed in `src/lib/stats.ts` from **final** matches only. Method, for the
backend team to reproduce or replace:

| Metric | Definition as implemented |
|---|---|
| Games / W / L | Count of final matches containing the player; win = own team score > opponent score |
| Win % | `wins / games`, `null` when games = 0 |
| Points for / against | Sum of own / opponent scores across those matches |
| Point differential | `pointsFor − pointsAgainst` |
| Average differential | `diff / games`, `null` when games = 0 |
| Average scored / conceded | `pointsFor / games`, `pointsAgainst / games` |
| Current streak | Trailing run of identical results from the latest match |
| Longest win streak | Max consecutive wins across the ordered match list |
| Sessions attended | Distinct `sessionId` values in the player's match list (**note:** counts sessions played in, not sessions RSVP'd) |
| Standings order | Eligible players (games ≥ `minGames`) first, then win % desc, then tiebreaker (`avgDiff` by default), then games desc, then name |
| Rank | Sequential 1..n over eligible players only; ineligible → `null` → rendered "NR" |
| Partnerships | Per unordered pair, aggregates of matches where they were teammates |
| Opponent breakdown | Per opponent player, aggregates from the player's perspective |
| Head-to-head | `asOpponents` and `asPartners` summaries, plus the last 6 shared matches |
| Trend series | Rolling win % after each game, cumulative differential, per-game margin |
| Monthly performance | Games grouped by `session.date.slice(0, 7)` |
| Undefeated sessions | Sessions where every recorded match for that player was a win |

**Not implemented, and must not be presented as real:** season-over-season comparison, "most
improved" scoring, skill rating derivation, margin-weighted rankings, opponent-strength adjustment,
any optimizer-based matchmaking quality metric.

Verified match records must remain the source of truth. Derived counters must never be stored as the
authoritative value — the current code recomputes everything, and that property should survive the
migration.

---

## 7. Gaps the schema must resolve (flagged, not decided here)

For Prompt 001B design; the frontend does not constrain these, but each one affects the DTOs.

1. **Byes are inferred, not stored.** `/sessions/:id` computes
   `confirmedPlayerIds − players on court` per round. If byes become real records, that page can
   read them directly — a small, contained change.
2. **Session state mismatch.** Frontend has `upcoming | live | completed`; operations need
   scheduled, check-in open, in progress, completed, cancelled. A cancelled session must not render
   as "Upcoming" with an active RSVP.
3. **Attendance vs RSVP.** Two separate concepts; only one array exists today.
4. **Scoring rules.** No target score, win-by-two flag or per-game history. Validation cannot be
   enforced by the current client.
5. **Score corrections.** No previous-value storage. Historical integrity must be server-side, and
   derived statistics must be recomputable after a correction.
6. **Timezone.** Display relies on the browser locale (`en-US`). The organisation timezone
   (`America/New_York`) must come from the backend, not the device.
7. **Tenancy.** Nothing is organisation-scoped today. Every read must become organisation-scoped so
   the same codebase can serve other clubs; club identity must move from `src/config/club.ts` into an
   organisation record (config remains the fallback/default).
8. **Guest players.** `status: 'guest'` exists but no guest has been modelled; guests must be
   playable without an account.
9. **Deleted vs archived.** The frontend has no concept of removal. Archiving must be modelled so
   historical matches keep resolving player ids.
10. **Public/private split.** Player has no private fields, which is correct. Private contact data
    needs a separate, separately-permissioned store, never merged into the public player payload.

---

## 8. Recommended integration order for the frontend

Cheapest-first, so the site keeps working at every step:

1. Add an async data adapter behind `getClubData()` returning the same shapes, sourced from one
   organisation. Prove the pages render unchanged.
2. Add loading/error states to `useClubData` consumers (they are the only real frontend rework).
3. Move `/players` and `/players/:slug` to real reads.
4. Move `/sessions/:id`, `/schedule`, `/matches` to real reads.
5. Move `/standings` and `/stats` to real reads — either compute in the browser from fetched
   matches (current algorithm, lowest risk) or from server aggregates (faster, needs parity tests).
6. Replace `/dashboard`'s hardcoded identity with the authenticated player.
7. Enable RSVP writes, then score writes, then notification preferences.
8. Delete `src/mocks/demoLeague.ts` and set `demoMode: false`.

Throughout: keep `src/lib/stats.ts` pure and UI-free, and keep `CLUB` as the only place club
identity is referenced.