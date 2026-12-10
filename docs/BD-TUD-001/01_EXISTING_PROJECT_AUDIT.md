# 01 · Existing Project Audit and 001A Technical Handoff

BD-TUD-001 / BD-TUD-001A · December 10, 2026 · Prepared by Claude Code (research and planning only)

This file is the consolidated, **verified** technical handoff that BD-TUD-001A asked for. Its source is the Readdy project export Shawn uploaded today (`project-16738640.zip`, 106 files, 214 KB). That export already contains two handoff documents written inside Readdy. Copies are in [`001A_source_reference/`](001A_source_reference/). I checked their key claims against the actual code. Where this file and those docs differ, this file says so.

## 0. Headline findings

1. **Domain mismatch, which must be resolved before any DNS work.** The code's canonical URL, Open Graph URL and `CLUB.domain` are all **`theusualdinks.com`**. The Build Day brief says **`UsualDinks.com`**. I could not reach either domain from this environment. **Shawn must confirm which domain was purchased.** See `09` §1.
2. **The frontend is clean and well-seamed for a backend.** It is a React 19 + Vite + TypeScript + Tailwind SPA. All data flows through one function (`getClubData()` in `src/data/repository.ts`). All statistics are pure functions in `src/lib/stats.ts`. Swapping the data source is a contained change.
3. **No backend of any kind exists.** No Supabase client, auth, env files or secrets. `@supabase/supabase-js@2.57.4` is already installed (unused), so **wiring Supabase needs no new dependency**.
4. **The real club context** (from `project_plan.md` and `src/config/club.ts`): The Usual Dinks Pickleball Club, about 20 players, Central Florida (`America/New_York`), Saturday sessions, rotating-partner doubles, one game per match to 11 win-by-2. Provisional standings: win %, then average point differential, minimum 3 games. The schema and migrations have been aligned to these facts.
5. **GitHub sync from Readdy needs a Readdy Pro plan or higher** (per the export's docs; Pro is $40/mo on Readdy's pricing page). Shawn's current Readdy plan is unknown. Readdy also cannot connect to a pre-made repo, so the GitHub plan is two repos (`02` §5).
6. **Verified vs assumed.** Everything in §1–7 and §9 was read from the export's code. Items marked *unconfirmed* (Readdy project ID, preview URL, domain, Hostinger plan, Readdy plan) are not in the source.

## 1. Project identification (items 1–4)

| Item | Value | Source |
|---|---|---|
| Readdy project name / ID | **Not in source.** Injected at build time as `__READDY_PROJECT_ID__`, unused by app code. Zip name suggests project **16738640** (unconfirmed) | `vite.config.ts`, zip filename |
| Project URL / preview URL | Not in source. Copy from the Readdy project header | — |
| Current frontend version | Readdy saved version 1. `package.json` is `react@0.0.0` (Vite default) | `docs/handoff-001a.md` |
| Intended production domain in code | `https://theusualdinks.com/` | `index.html:11,16`, `src/config/club.ts:13` |
| Git remote | None | Export has no `.git` and no `.gitignore` |

## 2. Framework and dependencies (item 5)

React 19.1 SPA · react-router-dom 7 · TypeScript 5.8 (loose: `strict: false`) · Vite 8 · Tailwind 3.4 · Recharts 3.2 (only `TrendChart`) · i18next (initialised, unused). Icons come from the Remix Icon and Font Awesome CDNs. Fonts come from Google Fonts.

**Installed but never imported (verified with grep):** `@supabase/supabase-js`, `firebase`, `@stripe/react-stripe-js`, `lucide-react`. Keep `supabase-js`. Removing the other three is a dependency change, so it is listed as a decision, not done.

## 3. Route inventory (item 6)

16 routes, all children of one `Layout` (`src/router/config.tsx`), with no code splitting.

| Path | Page | Data today | Auth (future) |
|---|---|---|---|
| `/` | home (Hero, ClubOverview, LatestResults, SpotlightAbout) | demo | Public |
| `/schedule` | schedule + CalendarView ("Court Dates") | demo, local RSVP state | Public read, Player RSVP |
| `/sessions/:id` | session-detail (rounds, courts, **derived byes**, session standings) | demo | Public read, Organizer writes |
| `/players` | players ("The Usual Suspects") | demo | Public |
| `/players/:slug` | player-profile ("The Record"). Tabs: **overview, history, partners, opponents, trends, records** | demo | Public (noindex) |
| `/standings` | standings ("Most Wanted"). Filters: season / all-time / 30d / 90d / session / custom range | demo | Public |
| `/stats` | stats (HeadToHead, Chemistry, RecordsTrends) | demo | Public |
| `/matches` | matches ("Case Files") | demo | Public |
| `/dashboard` | dashboard + LiveSession, hard-coded to `players[0]` | demo | **Player** |
| `/about` | about with `#contact` placeholder (no form) | config | Public |
| `/privacy`, `/terms` | legal **drafts** | static | Public |
| `/profile`, `/settings`, `/sign-in` | "Coming soon" placeholders | none | Player |
| `*` | NotFound | — | — |

Not built yet: any `/auth/*`, `/organizer` or admin route.

## 4. Source structure, types and mock data (items 7–9)

```
src/
  config/club.ts        branding, nav, standings rules, demoMode switch
  types/league.ts       Player, Session, Match, ClubData (view models)
  mocks/demoLeague.ts   9 players, 4 sessions, 18 final matches (all fictional)
  data/repository.ts    getClubData(): the single data seam
  hooks/useClubData.ts  memoised bundle + lookups (synchronous today)
  lib/stats.ts          pure stats: records, streaks, standings, pairs, H2H, trends
  lib/format.ts         formatters
  components/base|feature/*, pages/*/page.tsx (+ components/)
```

View models (verbatim shapes are in `001A_source_reference/handoff-001a.md` §5):

- **Player:** `id, slug, name, nickname, initials, status (active|inactive|guest), memberSince, skillRating, photoUrl`
- **Session:** `id, date, startTime?, location?, courts?, rounds?, format (text), status (upcoming|live|completed), season (text), confirmedPlayerIds[]`
- **Match:** `id, sessionId, round, court, teamA[2], teamB[2], scoreA, scoreB, status (final|scheduled|in_progress)`

Layering rule to preserve: `page → useClubData → repository → mocks`. Pages never import mocks directly. **Verified**: the only importer of `demoLeague.ts` is `repository.ts`.

## 5. Auth, database, env, build, deployment (items 10–14)

- **Auth components:** none. Header links and the `/profile`, `/settings`, `/sign-in` placeholders are to be replaced, not extended.
- **Database integration:** none. No `supabase/` folder, no SQL, no `.env`.
- **Env vars today** (build-time, not secret): `BASE_PATH` (default `/`), `IS_PREVIEW`, `PROJECT_ID`, `VERSION_ID`, `READDY_AI_DOMAIN`. **To add:** `VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY` (public by design). Nothing else ever reaches the browser.
- **Build:** `npm run build` writes **`out/`** (not `dist/`) **with source maps on**. Dev port 3000. `lint` uses `--max-warnings 0`.
- **Deployment needs:** build with `BASE_PATH=/`, upload `out/`, **SPA rewrite to `index.html`**, no long cache on `index.html`. `index.html` ships **`noindex, nofollow`** (flip at launch). No favicon or `og:image`. A CSP must allow cdnjs and Google Fonts.

## 6. Limitations and outstanding 001A items (items 15–16)

From the export, verified where it matters:

- Everything is synchronous and in-memory. Moving to real queries means `useClubData` needs loading and error states. **This is the largest frontend change.**
- RSVP is local `useState` (`SessionCard.tsx:22`). Score entry in `LiveSession` and the notification checkboxes are disabled.
- Byes are inferred per round. Ranks are sequential (no shared ranks). Players below 3 games show "NR".
- Timezone comes from the browser, not the club.
- No tests, error boundary or code splitting. TypeScript is not strict.
- Outstanding: favicon, `robots.txt`/`sitemap.xml`, `og:image`, contact form, spotlight-award calculation, season-over-season and "most improved" metrics (formula unapproved), real logo, privacy-driven profile indexing.

## 7. Plans and documentation (item 17)

`project_plan.md` (001A done, 001B = backend + organizer workflows, 002+ = live scoring, matchmaking, notifications, PWA), `docs/handoff-001a.md`, `docs/backend-data-contract.md`, `README.md`. No ERD, schema, API spec or test plan existed before this Build Day. **This deliverable set is the 001B architecture.**

## 8. Source-access process (Shawn's four questions)

| Need | Supported process |
|---|---|
| **Export the complete source** | Readdy → Code tab → Download (zip snapshot). Done today. Re-download after Readdy edits |
| **Dedicated GitHub repo `usualdinks`** | **Verified constraint:** Readdy can only *create* its own auto-named repo. It cannot connect to `usualdinks`. Claude Code's GitHub access can't create repos (HTTP 403 today). So: **Shawn creates private `Aoeauthority/usualdinks`** on github.com (the backend and docs repo) and grants the Claude GitHub App access. Separately, **Readdy creates the frontend repo** (Connects → GitHub → Create Repository → Push, Readdy Pro+). Never select an AoEAuthority repo |
| **If Readdy Pro isn't available** | The frontend stays in Readdy. Claude Code works from zip exports (read-only) plus the files it hands Readdy to apply (see `02` §5) |
| **Sync later Readdy changes** | Readdy Pushes to its own repo whenever Shawn likes. A snapshot Action preserves the previous `main` on every push. Claude Code pulls read-only |
| **Claude Code inspects without interfering** | Two repos, one writer each (`02` §5). Claude Code never edits Readdy-owned files independently. Integration files are delivered for Readdy to apply |

The export has no `.gitignore`. Ask Readdy to add one (`node_modules/`, `out/`, `.env*`) before its first Push.

## 9. Every mock-dependent surface → backend mapping

The full per-page and per-component table is in `001A_source_reference/backend-data-contract.md` §3 and §5. I verified it against the code. Here it is mapped to the **proposed schema** (`03`):

| Surface | Mock source | Shape today | Backend read (proposed) | Backend write (proposed RPC) | Auth |
|---|---|---|---|---|---|
| Home (all 4 sections) | `getClubData()` all arrays | Player[], Session[], Match[] | next `play_sessions` + `session_registrations`, latest final `matches`+`match_games`+`match_participants`, `v_season_standings` top 6, counts | — | Public |
| Schedule, CalendarView, SessionCard | sessions + players | Session + confirmedPlayerIds | `play_sessions` (+`venues.name`, `count(session_courts)`, `planned_rounds`, `seasons.name`), registrations with status `registered` | `register_for_session` ("I'm in"), `cancel_session_registration` ("Can't make it") | Public / Player |
| Session detail | sessions + matches + players | Session, Match[] by round/court | session, its matches ordered by `round_number`, `courts.label`. Byes stay derived (registered & present minus on-court) | Organizer: `admin_create_match`, `admin_set_attendance`, `admin_record_match_score` | Public / Organizer |
| Players, PlayerCard | players + matches | Player + PlayerStats | `players` public columns + `league_members` (`status`, `member_type`, `joined_at` → memberSince) | — | Public |
| Player profile, ProfileTabs (6) | players + matches | PlayerGame[] etc. | Player's final matches. Stats computed client-side by `stats.ts` (MVP), or from `v_player_stats` / `v_partnership_stats` / `v_head_to_head` | — | Public |
| Standings, LeaderboardTable | matches + sessions | StandingRow[] | MVP: all final matches for the season → `computeStandings()` (parity guaranteed). Later: `v_season_standings` (same rules) | — | Public |
| Stats hub (H2H, Chemistry, Records) | all | derived | same as profile | — | Public |
| Match history, MatchCard | matches | Match | final `matches` + games + participants, filtered by player/season/date | — | Public |
| Dashboard, LiveSession | `players[0]` | Player + games | `get_my_profile()`, own registrations, own matches, pending `score_submissions` | `submit_match_score`, `respond_to_score_submission`, update `player_preferences` | **Player** |
| Notification checkboxes (3) | none (disabled) | — | `player_preferences.email_session_reminders / email_court_assignments / email_results_posted` | update own row | Player |
| About `#contact` | none | — | — | `contact-form` Edge Function (new) | Public + CAPTCHA |
| `/profile`, `/settings`, `/sign-in` | none | — | Supabase Auth, `players`, `player_private`, `player_preferences` | Auth calls + own-row updates | Player |

**Adapter strategy (no redesign):** keep the `Player`/`Session`/`Match` view models. Add `src/data/adapters/supabase.ts` that maps DB rows to those shapes. For example, `initials` is computed, `status` comes from `league_members`, `startTime` and `date` are split from `starts_at` in `America/New_York`, `teamA`/`teamB` come from `match_participants.side`, and `scoreA`/`scoreB` from game 1. `getClubData()` becomes async behind a `CLUB.demoMode` / env switch. Pages are unchanged apart from loading and error states.
