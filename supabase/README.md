# Proposed migrations (BD-TUD-001), for review only

**Not applied to any Supabase project.** Tested only on a throwaway local PostgreSQL 16 with a
stub of Supabase's roles, `auth` schema and default privileges (`tests/00_local_supabase_stub.sql`).

| # | File | Contents |
|---|---|---|
| 0001 | `20261210000100_foundation_and_privileges.sql` | Revoke Supabase/Postgres default grants, `private` schema, enums, platform admins, append-only audit log, rate limiter |
| 0002 | `20261210000200_players_leagues_roles.sql` | Players (public/private/preferences), leagues, league admins/members, invitations, auth helpers, RLS |
| 0003 | `20261210000300_venues_seasons_sessions.sql` | Venues, courts, seasons, divisions, play sessions, registrations (RSVP + waitlist + attendance) |
| 0004 | `20261210000400_matches_and_scoring.sql` | Teams, matches, participants, official games, submissions, confirmations |
| 0005 | `20261210000500_notifications.sql` | Notifications + email queue state |
| 0006 | `20261210000600_rpc_functions.sql` | All server-side writes (registration, waitlist, scoring, corrections, invitations, admin) |
| 0007 | `20261210000700_stats_views.sql` | Standings/stat views (mirror `src/lib/stats.ts`) |
| 0008 | `../deferred/20261210000800_ratings_phase5.sql` | **Deferred (kept out of `migrations/` so it is never auto-applied).** Rating tables, apply only after approval |
| seed | `seed/seed_dev_demo_league.sql` (not named `seed.sql`, so the Supabase CLI never auto-loads it) | **Dev/local only.** The 001A demo dataset (9 players, 4 sessions, 18 matches) as real rows. Refuses to run if non-example users exist |

`rollback/` has one down script per migration (run newest first). The default-privilege
hardening is deliberately not reverted.

## Test results (local, 2026-12-10)

**All 29 checks pass:** 26 in `tests/01_security_and_workflow_tests.sql` (20 functional/security +
6 requested negative tests), plus N7 (`02_concurrent_capacity_test.sh`), N8
(`03_no_service_role_in_frontend.sh`) and standings parity (`04_standings_parity.ts`). A full
rollback to zero tables and a clean re-apply also succeed.

Requested negative tests (supplemental brief):

| Requirement | Test | Result |
|---|---|---|
| Anonymous visitors cannot perform administrative writes | N1 (direct insert/delete on 11 tables), T2 (admin RPCs) | PASS |
| Players cannot modify another player's private profile | N2, T4 | PASS |
| Players cannot grant themselves organizer permissions | N3 (league_admins, platform_admins, self-invite, admin RPC) | PASS |
| Players cannot alter unrelated matches | N4 (submit, confirm, admin-correct, direct update/delete) | PASS |
| Duplicate score submissions handled safely | N5 (idempotent retry, second pending blocked, opponent's competing submission blocked) | PASS |
| Unconfirmed results do not affect standings | N6 (pending and disputed excluded) | PASS |
| Capacity cannot be exceeded by concurrent registrations | N7: 24 parallel sessions race for 3 spots → exactly 3 registered, 21 waitlisted, positions 1–21 unique | PASS |
| Service-role credentials never in the frontend | N8 scans src/ and build output (PASS on the 001A source; FAILs correctly on a planted fake key) | PASS |
| Standings match the 001A browser algorithm | `04_standings_parity.ts` vs `v_season_standings` on the demo seed: 8/8 rows identical | PASS |

Functional/security checks:

- T1: every public table has RLS, anon has no write grants, anon can execute no public functions, every SECURITY DEFINER function pins `search_path`, private tables are unreachable, `players.user_id` is hidden from anon, players cannot write `match_games`
- T2/T2c/T10: anon is blocked from admin RPCs and the audit log, and can read every granted table/view without errors (before and after data exists)
- T3: a player cannot create a league; one player profile per account
- T4: players can't read others' private contact rows, edit others' profiles, or change their own status
- T5: capacity, waitlist, auto-promotion on cancel, notification queued
- T6: win-by-2 validation, no direct score writes, the submitter can't self-confirm, a teammate can't confirm, opponent confirmation finalizes, public stats update
- T7: corrections need a reason, are audited, and the audit log is immutable
- T8: admin invitation tokens are bound to the invited email; placeholder (guest) players stay unowned
- T9: 001A parity (12-10 accepted, NR below min games, "Can't make it" without a prior RSVP, unlimited capacity)

## How to run locally (Claude Code, Phase 1)

Use the Supabase CLI (`supabase start`) and copy these files to `supabase/migrations/`, then
`supabase db reset`. Port the SQL tests to pgTAP (`supabase test db`) so they run in CI.
