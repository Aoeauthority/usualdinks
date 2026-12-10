# 07 · Frontend Integration Contract

**Status:** verified against the 001A export (React 19 + Vite, 16 routes). Field names match the proposed migrations exactly. The per-surface mock → backend table is in `01` §9.

## 1. Rules for Readdy and Claude Code

1. **Visual design is Readdy's. Data wiring is Claude Code's.** Readdy keeps ownership of layout, components, branding and copy. Claude Code adds `src/lib/supabase.ts` and `src/data/adapters/supabase.ts`, which map DB rows to the **existing** `Player`/`Session`/`Match` view models, and makes `getClubData()`/`useClubData()` async. Pages keep their markup. `src/lib/stats.ts` stays pure and is reused unchanged.
2. **Readdy must not create or alter database tables, policies or Edge Functions** through its Supabase integration. Schema changes come only from reviewed migrations.
3. The frontend uses **only** the publishable (anon) key. Never paste any other key into Readdy chat or code.
4. All writes other than "edit my profile/preferences/contact" go through named RPCs. No `insert/update` on league tables from the browser.
5. Sample data already lives only in `src/mocks/demoLeague.ts` behind `CLUB.demoMode`. Readdy previews keep `demoMode` on. Production builds set it from env (`VITE_DEMO_MODE=false`), and a CI check fails a production build that still references the mocks.
6. Every data component must render four states: **loading** (skeleton matching the final layout), **empty** (friendly copy + next action), **error** (retry button, no raw error text), **success**.

## 2. Shared conventions

| Concern | Contract |
|---|---|
| Client | `createClient(VITE_SUPABASE_URL, VITE_SUPABASE_PUBLISHABLE_KEY)` |
| Current user | `supabase.auth.getSession()` + `rpc('get_my_profile')` → `{player, private, preferences, is_platform_admin, league_roles[]}`. Replaces `players[0]` on `/dashboard` |
| League context | Single league in MVP: `VITE_DEFAULT_LEAGUE_SLUG=usual-dinks` → `leagues` by slug |
| Pagination | Keyset or `range()`, 20 per page for lists (players, matches, notifications) |
| Dates | Stored UTC. Render in `leagues.timezone` |
| Errors from RPCs | Postgres `errcode` → UI message map: `28000` sign-in needed, `42501` not allowed, `22023` invalid input (show message), `P0001` business rule (show message), `P0429` slow down |
| Idempotency | Score submissions send a client-generated UUID `p_idempotency_key`. Reuse it on retry |
| Real-time | None in MVP. Refetch on focus and after mutations. Optional later: realtime on `session_registrations` for live rosters |

## 3. Page-by-page mapping

### Homepage `/` (public)
- Queries: next 3 `play_sessions` (`status=scheduled`, `starts_at > now()`, order asc) with registered counts. Last 5 final `matches` with participants and `match_games`. Top 5 of `v_season_standings` for the active season.
- Empty: "No sessions scheduled yet". Hide the results block when empty.
- Auth: none.

### Schedule `/schedule` (list + calendar, public)
- Query: `play_sessions` by date range (calendar month or list page of 20), join `venues(name)`, count of `session_registrations` with `status=registered`.
- Signed-in extra: the caller's own registration status per session (filter `session_registrations` by own `player_id`).
- Empty: "Nothing scheduled in this range". Pagination: date-range windows.

### Session details `/sessions/:id` (public read, actions signed in)
- Queries: session + venue + `session_courts→courts`. Roster: `session_registrations` (`registered` ordered by `registered_at`, `waitlisted` ordered by `waitlist_position`) joined to `players(display_name, slug, avatar_url)`. Matches for the session.
- Mutations: `rpc('register_for_session', {p_session_id})` → `{reg_status, reg_waitlist_position}`. `rpc('cancel_session_registration', {p_session_id})`.
- Staff-only: `admin_set_attendance`, `admin_remove_registration`, `admin_create_match`, `admin_cancel_session`.
- States: full → "Join waitlist (#n)". Closed window → disabled with reason. Cancelled session → banner with reason.

### Player directory `/players` (public)
- Query: `players` (`id, display_name, slug, avatar_url, home_city, self_rated_skill`), search on `display_name` (`ilike`), 20 per page.
- Empty search: "No players match". Never show phone or email.

### Player profile `/players/:slug` (public, six tabs, noindex)

| Tab | Source |
|---|---|
| overview | player + `stats.ts` summary from the player's final matches |
| history | the player's final matches (paginate past 50) |
| partners | `stats.ts` partner breakdown (or `v_partnership_stats`) |
| opponents | `stats.ts` opponent breakdown (or `v_head_to_head`) |
| trends | `stats.ts` trend series (unchanged). Phase 5 can add `rating_history` |
| records | `stats.ts` personal records |

MVP: fetch the player's final matches once and keep using `stats.ts`. At about 20 players this is a few hundred rows a season.

If the player opted out of public stats, stat views return no rows. Show "This player keeps their stats private."

### Standings `/standings` (public)
- MVP: fetch final matches for the selected window (all existing filters: season, all-time, last 30/90 days, session, custom range) and keep using `computeStandings()`. `v_season_standings` gives the identical result for the season filter and backs parity tests.
- Show `rank, played, wins, losses, win_pct, point_diff`. "Unranked" section below the minimum matches.

### Statistics hub `/stats` (public)
- Leaderboards from `v_player_stats` (most wins, best win % with minimum played), top partnerships from `v_partnership_stats`. Compute "most active" from `v_player_match_results` counts.

### Match history `/matches` (public)
- Query: `matches` `status=final` ordered by `finalized_at desc`, 20 per page, with participants and games. Filters: season, player.

### Player dashboard `/dashboard` (signed-in only. Signed-out visitors keep the existing demo preview or are sent to `/sign-in`: decision for Shawn)
- Profile completeness from `get_my_profile`.
- My upcoming sessions (own `session_registrations` in `registered|waitlisted` + session).
- **Action needed:** matches where I'm a participant and a `score_submissions` row is `pending` from the other side → Confirm / Dispute (`respond_to_score_submission`).
- My recent results (`v_player_match_results`). Unread `notifications` (mark read via `update notifications set read_at`).
- Submit score for my `scheduled` matches (`submit_match_score`).

### About `/about`, Privacy `/privacy`, Terms `/terms`
Static. Privacy/terms need legal review and must describe the data collected (see `08` §10).

### Contact (`/about#contact`)
Form → `contact-form` Edge Function (Turnstile check, rate limited, emails Shawn via Resend). No table needed for the MVP.

### Auth: existing `/sign-in`, `/profile`, `/settings`, plus new `/auth/callback`, `/auth/reset`, `/onboarding`
Supabase Auth calls (`signUp`, `signInWithPassword`, `signInWithOtp`, `resetPasswordForEmail`, `updateUser`, `signOut({scope:'global'})`). `/profile` edits `players` (own row) and `player_private`. `/settings` edits `player_preferences`, sign-out-everywhere and delete account (Edge Function). `/sign-in` hosts password and magic-link sign-in plus the sign-up tab. These keep their existing routes. Readdy designs the forms in place of the "Coming soon" states.

### Organizer area `/organizer/*` (new routes; 001A has none; design by Readdy)
League settings, venues/courts, seasons, sessions (create/duplicate/publish/cancel), roster and check-in, match creation, disputes queue (`matches.status = disputed`), score correction, admin invitations, audit log viewer. **Hidden UI is not security.** Every admin action is also enforced server-side.

## 4. Readdy hand-off checklist

Readdy needs to design (no data wiring):
- Loading skeleton, empty and error states for each page above
- `/sign-in` form (password, magic link, sign-up), `/onboarding`, `/auth/callback` interstitial, `/auth/reset`, real `/profile` and `/settings` forms
- Dashboard "Action needed" card (confirm/dispute score)
- Waitlist badge and position on schedule and session pages
- Organizer screens listed above (simple, mobile-first, usable courtside)
- "Provisional / unofficial rating" label styles (Phase 5)
- Notification bell and list
