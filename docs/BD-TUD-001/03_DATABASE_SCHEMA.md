# 03 · Database Schema

Proposed migrations are in [`migrations/`](../../supabase/). They have been **applied and tested only on a throwaway local Postgres 16** with a Supabase stub. Nothing was applied to any Supabase project. Test results: all 29 security, workflow, concurrency and parity checks pass, and a full rollback/re-apply cycle succeeds (`migrations/README.md`).

## 1. Design principles

1. **Players ≠ accounts.** `players` is the league identity. `auth.users` is the login. A player can exist before signing up (admin-created placeholder) and be claimed later.
2. **Multi-league from day one, single league in practice.** Every operational row hangs off `league_id`, so a commercial expansion needs no re-modeling.
3. **Store facts, derive statistics.** Official game scores are stored once (`match_games`). Standings, win %, partnerships and head-to-head are **views**, so a correction updates everything instantly with no recalculation job.
4. **One state per player per session.** Registration, waitlist and attendance share one row (`session_registrations`) instead of three tables that could disagree.
5. **History is never rewritten silently.** Corrections create a new `admin_entered` submission, bump `matches.version`, and write `audit_log` with before/after.

## 2. Entity relationship diagram

```mermaid
erDiagram
  AUTH_USERS ||--o| PLAYERS : "claims"
  AUTH_USERS ||--o{ PLATFORM_ADMINS : ""
  AUTH_USERS ||--o{ LEAGUE_ADMINS : ""
  AUTH_USERS ||--o{ NOTIFICATIONS : "receives"
  PLAYERS ||--o| PLAYER_PRIVATE : ""
  PLAYERS ||--o| PLAYER_PREFERENCES : ""
  LEAGUES ||--o{ LEAGUE_ADMINS : ""
  LEAGUES ||--o{ LEAGUE_MEMBERS : ""
  PLAYERS ||--o{ LEAGUE_MEMBERS : ""
  LEAGUES ||--o{ ADMIN_INVITATIONS : ""
  LEAGUES ||--o{ VENUES : ""
  VENUES ||--o{ COURTS : ""
  LEAGUES ||--o{ SEASONS : ""
  SEASONS ||--o{ DIVISIONS : ""
  LEAGUES ||--o{ PLAY_SESSIONS : ""
  SEASONS |o--o{ PLAY_SESSIONS : ""
  VENUES |o--o{ PLAY_SESSIONS : ""
  PLAY_SESSIONS ||--o{ SESSION_COURTS : ""
  COURTS ||--o{ SESSION_COURTS : ""
  PLAY_SESSIONS ||--o{ SESSION_REGISTRATIONS : ""
  PLAYERS ||--o{ SESSION_REGISTRATIONS : ""
  SEASONS ||--o{ TEAMS : ""
  TEAMS ||--o{ TEAM_MEMBERS : ""
  PLAYERS ||--o{ TEAM_MEMBERS : ""
  LEAGUES ||--o{ MATCHES : ""
  SEASONS |o--o{ MATCHES : ""
  PLAY_SESSIONS |o--o{ MATCHES : ""
  COURTS |o--o{ MATCHES : ""
  MATCHES ||--|{ MATCH_PARTICIPANTS : "2 or 4"
  PLAYERS ||--o{ MATCH_PARTICIPANTS : ""
  MATCHES ||--o{ MATCH_GAMES : "official score"
  MATCHES ||--o{ SCORE_SUBMISSIONS : ""
  SCORE_SUBMISSIONS ||--o{ SCORE_CONFIRMATIONS : ""
  PLAYERS ||--o{ SCORE_CONFIRMATIONS : ""
  LEAGUES |o--o{ AUDIT_LOG : ""
  PLAYERS ||--o{ PLAYER_RATINGS : "phase 5"
  MATCHES ||--o{ RATING_HISTORY : "phase 5"
```

Derived views (no storage): `v_player_match_results`, `v_season_standings`, `v_player_stats`, `v_partnership_stats`, `v_head_to_head`.

## 3. How the brief's entities map

| Brief entity | Implemented as |
|---|---|
| User accounts | `auth.users` (Supabase) |
| Player profiles / preferences | `players`, `player_private`, `player_preferences` |
| League administrators | `league_admins` (owner/admin/scorekeeper), `platform_admins`, `admin_invitations` |
| Leagues, seasons, divisions | `leagues`, `seasons`, `divisions` |
| Courts, venues | `courts`, `venues` |
| Playing sessions | `play_sessions` (+ `session_courts`) |
| Registrations, waitlists, attendance | `session_registrations` (one row, three concerns) |
| Teams | `teams`, `team_members` (fixed-team seasons only) |
| Doubles partnerships | **Derived**: `v_partnership_stats` from `match_participants` |
| Matches, participants, scores | `matches`, `match_participants`, `match_games` |
| Score submissions, confirmations | `score_submissions`, `score_confirmations` |
| Standings, player statistics | **Derived views** |
| Player ratings, rating history | `player_ratings`, `rating_history` (Phase 5, migration 0008 deferred) |
| Notifications | `notifications` (in-app + email queue state) |
| Admin audit logs | `audit_log` (append-only, trigger-enforced) |

## 3a. Alignment with the 001A frontend (verified from the export)

| 001A view model / UI | Schema |
|---|---|
| `Player.name`, `nickname`, `slug`, `photoUrl`, `skillRating` | `players.display_name`, `nickname`, `slug`, `avatar_url`, `self_rated_skill` |
| `Player.initials` | Computed in the adapter (not stored) |
| `Player.status` active/inactive/guest, `memberSince` | `league_members.status` + `member_type ('member'\|'guest')`, `joined_at` |
| `Session.date`, `startTime` | `play_sessions.starts_at` rendered in `leagues.timezone` (America/New_York) |
| `Session.location`, `courts`, `rounds`, `format`, `season` | `venues.name`, `count(session_courts)`, `planned_rounds`, `format` + `play_style`, `seasons.name` |
| `Session.status` upcoming/live/completed | `scheduled` / `in_progress` / `completed` (+ `draft`, `cancelled` hidden or bannered) |
| `Session.confirmedPlayerIds` | `session_registrations` where `status = 'registered'` |
| RSVP "I'm in" / "Can't make it" / not responded | `registered` (or `waitlisted`) / `declined` or `cancelled` / no row |
| `Match.round`, `court`, `teamA/B`, `scoreA/B` | `matches.round_number`, `court_id`, `match_participants.side`, `match_games` game 1 |
| Byes per round | Derived (registered & present minus on-court players), as in 001A |
| Dashboard notification checkboxes | `player_preferences.email_session_reminders`, `email_court_assignments`, `email_results_posted` |
| `CLUB.standings` (minGames 3, winPct, avgDiff) | `leagues.standings_min_games` + `v_season_standings` (same ordering) |
| Single game to 11, e.g. 12-10 | default `scoring_rules` `{games_to_win:1, points_to_win:11, win_by:2}` |

## 4. Table reference

Legend: **Own** = who owns the row. **Read/Write** = effective access after RLS and grants. Writes marked *RPC* are only possible through the server functions in migration 0006.

### Identity and roles

**`players`**: public league identity.
- PK `id` uuid · FK `user_id → auth.users` (nullable, unique, `set null` on user deletion)
- Required: `display_name` (2–60), `slug` (kebab-case, unique)
- Constraints: https-only avatar URL, bio ≤500, `self_rated_skill` 1.0–6.0 (*self-reported, not DUPR*)
- Indexes: `lower(display_name)`, partial on active
- Own: the linked user. Placeholders are owned by league admins
- Read: anyone sees directory columns of active, visible players. `user_id`/`status` are **not granted to anon**. Write: owner (limited columns), league admins of that player's leagues, platform admins
- Lifecycle: on account deletion, `user_id` is nulled and the profile is anonymised ("Former player"), so match history stays consistent. Hard delete only if no matches

**`player_private`**: phone, emergency contact. PK/FK `player_id`. Read/write: owner and that player's league admins only. Lifecycle: deleted with the account.

**`player_preferences`**: email opt-ins (session reminders, court assignments, results posted, score requests, waitlist), `show_stats_publicly`, preferred format. PK/FK `player_id`. Owner only.

**`platform_admins`**: PK/FK `user_id`. No API write access at all. Managed by Shawn in the SQL editor. Users can only see their own row.

**`league_admins`**: PK (`league_id`, `user_id`), role `owner|admin|scorekeeper`. Written only by `admin_create_league` / `accept_admin_invitation`.

**`league_members`**: PK (`league_id`, `player_id`), status, `member_type` (`member`/`guest`). Self-join for public leagues via `join_league`. Admin changes via `admin_set_league_member` (audited).

**`admin_invitations`**: PK `id`, unique `token_hash` (sha256, raw token never stored), unique open invite per (league, email), 7-day expiry. Read: league owners/admins (hash column not granted).

### League operations

**`leagues`**: PK `id`, unique `slug`. Required `name`, `timezone` (IANA). `standings_min_games` (default 3). `default_scoring_rules` jsonb `{games_to_win, points_to_win, win_by, max_points}`. Read follows `visibility` (`public` or `members`). Create: platform admin RPC. Update: league owner/admin.

**`venues`** → `leagues`. **`courts`** → `venues`, unique (`venue_id`, `label`). Read with league. Write: league admin. Lifecycle: `status = archived`, never hard-deleted once used by a match (`on delete restrict` from `session_courts`).

**`seasons`** → `leagues`, unique (`league_id`, `slug`), `ends_on ≥ starts_on`, optional `scoring_rules` override. Draft seasons are hidden from non-admins.

**`divisions`** → `seasons`, unique (`season_id`, `name`), format, optional skill band.

**`play_sessions`** → `leagues` (+ optional season, division, venue). Required `title`, `starts_at`, `ends_at`. `capacity` 1–256 or null (no limit). `play_style` (default `rotating_partners`), `planned_rounds`. Optional registration window and late-cancel cutoff. Status `draft|scheduled|in_progress|cancelled|completed`. Indexes: (`league_id`, `starts_at`), partial upcoming. Draft sessions are hidden from non-admins.

**`session_courts`**: PK (`session_id`, `court_id`).

**`session_registrations`**: unique (`session_id`, `player_id`). Status `registered|waitlisted|declined|cancelled|removed`. `waitlist_position` is required iff waitlisted (CHECK). `attendance`, `late_cancel`, `promoted_at`. Read: roster is public with the league (no private data). Write: *RPC* only (`register_for_session`, `cancel_session_registration`, `admin_remove_registration`, `admin_set_attendance`). Capacity is enforced under a row lock on the session, so two simultaneous sign-ups cannot both take the last spot.

### Matches and scoring

**`teams`**, **`team_members`**: optional fixed teams per season. League admin writes.

**`matches`** → league (+ optional season, division, session, court). `format`, `status scheduled|awaiting_confirmation|disputed|final|void`, `scoring_rules` **snapshot** (rule edits never rewrite history), `winner_side`, `finalized_at/by`, `version`. CHECK: `final` ⇔ winner and finalized_at set. Public read: `scheduled` and `final` only. Participants and staff also see pending/disputed. Write: *RPC* only.

**`match_participants`**: PK (`match_id`, `player_id`), `side` 1|2. Player FK is `restrict`, so history cannot be orphaned.

**`match_games`**: PK (`match_id`, `game_number` 1–5), points 0–99, no ties. **The only official score.** Written only by `private.apply_final_score`.

**`score_submissions`**: games jsonb, status `pending|confirmed|disputed|superseded|rejected|admin_entered`, `idempotency_key` unique per user. **Partial unique index: one pending submission per match.** Read: participants + league staff.

**`score_confirmations`**: unique (`submission_id`, `player_id`), `confirm|dispute` + reason.

### Platform

**`notifications`**: per user. Type allow-list, internal `link_path` only, `email_status` queue state. Owner can read and mark read. Lifecycle: purge read notifications after 180 days (scheduled job, Phase 6).

**`audit_log`**: bigint identity. Action, entity, league, actor, reason, before/after jsonb. **Append-only via trigger**. Read: platform admins, and league owners/admins for their league. Lifecycle: retain ≥2 years.

**`private.rate_limits`**: fixed-window counters per (user, action). Not reachable through the API.

### Phase 5 (migration 0008, deferred)

**`player_ratings`** PK (`player_id`, `league_id`, `format`, `system`) and **`rating_history`** (append-only, unique per player+match). Written only by a service-role job. See `05`.

## 5. Computed vs stored statistics

| Statistic | Approach | Why |
|---|---|---|
| Season standings (W-L, win %, point diff, rank) | View | Small data. Always consistent with corrections |
| Career stats by format | View | Same |
| Partnership and head-to-head records | View | Avoids a `partnerships` table that drifts |
| Match history | Query on `matches` + `match_games` | Already normalised |
| Ratings and rating history | **Stored** (Phase 5) | Order-dependent and expensive to replay on every read |
| Session counts (registered/waitlisted) | Query at read time | Trivial |

**Escalation trigger:** if the standings view exceeds ~200 ms at p95, add a `season_standings` table refreshed inside `apply_final_score`. That should not happen below tens of thousands of matches.

## 6. Data lifecycle summary

- Seasons and sessions are archived, not deleted.
- Matches are voided, not deleted.
- Account deletion: auth user deleted by an Edge Function (service role). The player profile is anonymised and kept if it has match history, otherwise deleted. `player_private` and `player_preferences` are deleted. Notifications cascade.
- Audit rows are never deleted by the application.
