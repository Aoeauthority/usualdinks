# 09 · Frontend Data Contract

BD-TUD-002 · December 10, 2026 · Claude Code

Canonical source: `contract/frontend/` in `Aoeauthority/usualdinks`. Readdy applies these files verbatim; it does not rewrite them.

## 1. Files

| Path (in the frontend) | Replaces / adds | Purpose |
|---|---|---|
| `src/lib/supabase.ts` | new | Browser client (lazy singleton, PKCE). Reads public config only. Refuses secret keys and non-anon JWTs. |
| `src/data/dataSource.ts` | new | Chooses `supabase` (default) or `demo`. Demo is impossible in production builds. |
| `src/data/errors.ts` | new | `DataError` with `kind`: `config`, `network`, `unauthorized`, `not_found`, `rate_limited`, `server` |
| `src/data/repository.ts` | **replaces** 001A sync `getClubData()` | Async `ClubRepository` interface + `getRepository()` |
| `src/data/adapters/supabase.ts` | new | Reads the DB through the REST API (RLS applies) and maps to 001A view models |
| `src/data/adapters/demo.ts` | new | Returns `src/mocks/demoLeague.ts` with `isDemo: true` |
| `src/hooks/useClubData.ts` | **replaces** 001A hook | Same fields as before, plus `status`, `error`, `retry` |
| `.env.example` | new | Variable names, no real values |

`@supabase/supabase-js@2.57.4` is already in the 001A `package.json`: **no new dependency.**

## 2. Environment variables (all public)

| Variable | Example | Notes |
|---|---|---|
| `VITE_SUPABASE_URL` | `https://<ref>.supabase.co` | https required (http allowed only for 127.0.0.1/localhost) |
| `VITE_SUPABASE_PUBLISHABLE_KEY` | `sb_publishable_…` | Publishable (or legacy anon) key. **Never** a secret / service_role key |
| `VITE_LEAGUE_SLUG` | `usual-dinks` | Which league the site shows |
| `VITE_DATA_SOURCE` | `supabase` | `demo` only works with `npm run dev` (non-production mode) |

## 3. Types

Unchanged 001A view models (`src/types/league.ts`): `Player`, `Session`, `Match`, `ClubData`. The adapter produces exactly these, so `src/lib/stats.ts` and all pages keep working.

## 4. Data mapping

| View model field | Database source |
|---|---|
| `Player.id / slug / name / nickname / photoUrl` | `players.id / slug / display_name / nickname / avatar_url` via `league_members` |
| `Player.status` | `league_members.member_type = guest` → `guest`; else `active` / `inactive` (archived members omitted) |
| `Player.memberSince` | `league_members.joined_at` (date) |
| `Player.skillRating` | always `null` (ratings deferred) |
| `Session.date / startTime` | `play_sessions.starts_at` in the **league time zone** (America/New_York); `startTime = null` when `start_time_tbd` |
| `Session.status` | `scheduled→upcoming`, `in_progress→live`, `completed→completed`; `cancelled` and `draft` omitted (no 001A status yet) |
| `Session.location / courts / rounds / season / format` | venue name / count of `session_courts` / `planned_rounds` / season name / `play_style` label |
| `Session.confirmedPlayerIds` | registrations with status `registered` |
| `Match.teamA / teamB` | `match_participants` side 1 / side 2 |
| `Match.scoreA / scoreB` | official `match_games` points (MVP: one game); `0` unless final |
| `Match.status` | `final→final`, `scheduled→scheduled`, awaiting confirmation / disputed → `in_progress`; void omitted |
| `Match.court / round` | digits in the court label / `round_number` |

Only **final** matches ever carry scores, so unconfirmed or disputed results can never reach the browser's statistics (F16).

## 5. Loading, empty and error states (pages must implement)

| `status` | Collections | Page must show |
|---|---|---|
| `loading` | empty | A skeleton/spinner. Never the empty-state copy and never demo data |
| `ready`, data empty | empty | The existing empty states ("No sessions yet", etc.) |
| `ready` | populated | Normal page |
| `error` | **empty** | An error panel by `error.kind`: `unauthorized`/`not_found` → "Sign in with your invited account" (members-only club); `network` → "Can't reach the server" + **Retry** (`retry()`); `rate_limited` → "Too many requests, try again shortly"; `config`/`server` → "Something went wrong" + Retry |

**No silent fallback:** when a real request fails, the hook returns empty collections and an error. It never substitutes demo data (F18, F19).

`isDemo` comes from the hook. Pages and `Layout` must use `isDemo` (not `CLUB.demoMode`) to decide whether to show the demo banner and "Demo only" notes.

## 6. API surface the frontend may use

Reads (REST, RLS-enforced): `leagues`, `league_members` (+ embedded `players`), `play_sessions` (+ `seasons`, `venues`, `session_courts`, `session_registrations`), `matches` (+ `courts`, `match_participants`, `match_games`), `notifications` (own), the 5 stats views.

Writes: **RPCs only** (`/rest/v1/rpc/<name>`), all requiring a verified, signed-in user:

| RPC | Who | Notes |
|---|---|---|
| `get_my_profile()` | any signed-in user | includes `email_verified` |
| `register_for_session(p_session_id)` / `cancel_session_registration(p_session_id)` | league members | returns `reg_status`, `reg_waitlist_position` |
| `submit_match_score(p_match_id, p_games, p_idempotency_key)` | participants | `p_games = [{"s1":11,"s2":7}]`; reuse the key on retry |
| `respond_to_score_submission(p_submission_id, p_decision, p_reason)` | opponents | `confirm` / `dispute` (reason required) |
| `accept_invitation(p_token)` | invited user | token from the invite link |
| `join_league(p_league_id)` | only if `self_join_enabled` | off by default |
| Organizer RPCs (`admin_*`, `create_member_invitation`, `revoke_invitation`, `create_admin_invitation`) | staff | organizer UI is a later Build Day |

Error codes surfaced: `42501` not allowed / email not verified (hint `verify_email`); `P0001` business rule (e.g. "registration is closed"); `22023` invalid input; `P0429` rate limited; `23514` cross-league reference.
