# 12 · Database Test Review

> **Status update (BD-TUD-002, Dec 10, 2026):** Some statements below are out of date. The `Aoeauthority/usualdinks` repo now exists (created by Shawn) and this work is in **draft PR #1, not merged**. The "29 checks" were 26 SQL assertions + 1 concurrency scenario + 1 secret-scan script + 1 parity comparison, run on plain PostgreSQL 16 (not Supabase). Leagues now default to members-only and invitation-only, and the placeholder-player session flag was replaced (migration 0009). See `docs/BD-TUD-002/01_ARCHITECTURE_RECONCILIATION.md` §3.

BD-TUD-001B · December 10, 2026

**Where these ran:** a throwaway **local PostgreSQL 16** with a stub of Supabase's roles (`anon`, `authenticated`, `service_role`), `auth.users`, `auth.uid()`, and Supabase's permissive default privileges (`supabase/tests/00_local_supabase_stub.sql`). Identity is simulated by `SET ROLE` + `request.jwt.claim.sub`. **No real Supabase project, JWT, PostgREST API, Auth server or Storage was involved.**

## 1. The 26 passing SQL tests (`01_security_and_workflow_tests.sql`)

| # | Test | What it proves |
|---|---|---|
| 1 | T1 privilege audit | Every public table has RLS. anon has no write grants. anon can execute no public function. Every SECURITY DEFINER function pins `search_path`. Private tables are unreachable. `players.user_id` is hidden from anon. Players cannot write `match_games` |
| 2 | T2 anon admin RPC blocked | anon calling `admin_create_league` → permission denied |
| 3 | T2b anon audit_log blocked | anon cannot read the audit log |
| 4 | T2c anon reads (empty DB) | Every table/view/column granted to anon is readable without errors |
| 5 | T3a player cannot create league | Platform-admin RPC rejects a normal player |
| 6 | T3b one player per account | A second profile for the same user is rejected |
| 7 | T4 privacy | A player sees only their own private row, cannot edit another profile, cannot change their own `status` |
| 8 | T5 capacity and waitlist | Capacity 2 → third player waitlisted. A cancel promotes them and queues a notification. Retrying registration is idempotent |
| 9 | T6a win-by-2 | 11-10 is rejected |
| 10 | T6b direct score write | Player INSERT into `match_games` is denied |
| 11 | T6c self-confirm | The submitter cannot confirm their own score |
| 12 | T6d teammate confirm | A teammate cannot confirm |
| 13 | T6 confirm → final | Opponent confirmation finalizes, and anon sees the result and stats |
| 14 | T7a correction reason | Correcting a final score without a reason is rejected |
| 15 | T7 correction audited | The correction changes the winner, writes `audit_log`, and the audit log rejects UPDATE |
| 16 | T8a bad invite token | A random token is rejected |
| 17 | T8b invite email binding | A valid token used by a different account is rejected |
| 18 | T8 invite + placeholder | Accepting grants the role. An organizer-created guest player stays unowned |
| 19 | T9 001A parity | 12-10 accepted, NR below 3 games, "Can't make it" with no prior RSVP, unlimited capacity |
| 20 | T10 anon reads (with data) | Same sweep as T2c after data exists, so policies actually evaluate |
| 21 | N1 anon admin writes | INSERT and DELETE denied on 11 core tables |
| 22 | N2 others' private profile | UPDATE/INSERT on another player's private row and preferences have no effect or are denied |
| 23 | N3 self-promotion | No self-insert into `league_admins`/`platform_admins`, no self-invite, no admin RPC |
| 24 | N4 unrelated matches | A non-participant cannot submit, confirm, admin-correct, update or delete |
| 25 | N5 duplicate submissions | Same-key retry returns the original. A second pending submission and an opponent's competing submission are blocked. Exactly 1 row stored |
| 26 | N6 unconfirmed results | Pending and disputed results never reach `match_games`, standings or stats |

**Additional checks outside the SQL file (also passing):** N7 concurrent capacity (24 parallel connections, 3 spots → exactly 3 registered, waitlist 1–21 gapless) · N8 frontend secret scan (clean on the 001A source, catches a planted key) · standings parity (DB view = 001A `computeStandings()` on the demo data, 8/8 rows) · rollback of all migrations to zero tables and clean re-apply.

## 2. Important scenarios NOT yet tested

### A. Need a real Supabase environment (BD-TUD-002)

| Scenario | Why local can't prove it | How to test in dev |
|---|---|---|
| **Real JWTs and claims**: `auth.uid()` from a signed token, expired/tampered tokens rejected | The stub reads a session setting | Call the REST API with tokens from real dev users. Tamper with the signature or an expired token → 401 |
| **PostgREST API authorization**: anon key vs user session vs no key | No HTTP layer locally | Script `curl`/supabase-js calls for every table and RPC as anon, player, organizer. Expect 401/403/empty |
| **Exposed schemas**: `private` must not be reachable | Config lives in the Supabase dashboard | `POST /rest/v1/rpc/is_platform_admin` and `/rest/v1/rate_limits` → 404 |
| **GraphQL endpoint** (`pg_graphql`) exposing the same tables | Not installed locally | Query `/graphql/v1` as anon. **Recommend disabling pg_graphql** if unused |
| **Supabase's real default privileges**: objects created by `supabase_admin` or via the dashboard | The stub only mimics `postgres` defaults | Run Security Advisor + re-run T1 against dev |
| **Email verification gate**: unverified users must not register or play | Depends on the Auth "Confirm email" setting | Sign up without confirming → no session. **Also add a DB guard** (gap below) |
| **Auth flows**: magic link, reset, redirect allow-list, Turnstile, Auth rate limits | Auth server not local | Manual + scripted checks against dev |
| **Realtime**: tables must not leak via the Realtime publication | Not configured | Confirm no tables are in `supabase_realtime` (MVP uses none) |
| **Storage permissions** | No buckets in the MVP | N/A until avatars. Then test private bucket + `storage.objects` RLS |
| **Edge Functions** (`send-notification-emails`, `delete-account`, `contact-form`) | Not written yet | Unit + integration tests when built (Phase 2–3) |
| **Backup/restore** | Platform feature | Restore drill in Phase 6 |

### B. Testable locally but not yet covered (add in BD-TUD-002 pgTAP port)

- Organizer RPCs: `admin_set_attendance`, `admin_cancel_session` (notifies), `admin_remove_registration` (promotes), `admin_void_match`; **scorekeeper vs admin boundaries** (a scorekeeper cannot void or cancel)
- Invitation expiry and revocation. Re-use of an accepted token
- Rate limit actually tripping (`P0429`)
- Registration window closed / session started / cancelled session / archived member re-joining
- `visibility = 'members'` leagues hidden from anon. Draft seasons and sessions hidden from players
- Stats opt-out (`show_stats_publicly = false`) hides career, partner and H2H rows but not standings
- Concurrent confirm vs dispute on the same submission
- Notifications: users can mark only their own as read and cannot change other columns

### C. Gaps found during this review (fix in BD-TUD-002)

1. **No DB-level email-verified check.** Relying on the Auth setting alone is one config slip away from unverified accounts registering. Add `private.require_verified()` (checks `auth.users.email_confirmed_at`) to every player write RPC.
2. **`tud.placeholder_insert` flag.** It cannot be set through the REST API, but to be safe the trigger should also require that the caller is a league admin.
3. Production source maps are on in the 001A Vite config (`build.sourcemap: true`). Not a DB issue, but recorded in `08`.
