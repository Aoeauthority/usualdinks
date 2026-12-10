# 02 · Database Hardening (migration 0009)

BD-TUD-002 · December 10, 2026 · Claude Code

File: `supabase/migrations/20261210000900_security_hardening.sql` · Rollback: `supabase/rollback/20261210000900_down.sql`
Every item below is covered by an automated check; IDs refer to `04_AUTOMATED_TEST_RESULTS.md`.

## 1. Verified email enforced in the database

| Layer | Mechanism | Evidence |
|---|---|---|
| RPCs (all player and organizer writes) | `private.require_uid()`, which every RPC calls first, now also requires `auth.users.email_confirmed_at IS NOT NULL` (errcode 42501, hint `verify_email`). | H1.1, H1.2 |
| Direct table writes | A **RESTRICTIVE** policy `<table>_verified_<insert/update/delete>` on all 13 tables `authenticated` can write. Restrictive policies are AND-ed with every permissive policy, so no current or future permissive policy can let an unverified account write. | H1.4–H1.6 |
| Auth server | `enable_confirmations = true`: GoTrue refuses password sign-in until the email is confirmed. | A7 |

Works with the real Supabase Auth schema (`auth.users.email_confirmed_at`, set by email confirmation, magic link and OTP). Onboarding still works: a verified new account can create its profile (H1.8). Reads stay available to an unverified account, and `get_my_profile()` now returns `email_verified` so the UI can show a "verify your email" state (H1.3).

## 2. Placeholder players: a session flag is no longer authorization

BD-TUD-001's trigger let anyone who set `tud.placeholder_insert = 'on'` create an unowned player. 0009 replaces it:

- `private.players_set_owner()` is now **SECURITY INVOKER** and keyed on `current_user`. Any insert that arrives through the Data API (`anon`/`authenticated`) is forced to `user_id = auth.uid()`. The flag is ignored (H2.2).
- `players.user_id` is not insertable by API roles at all (column grant) (H2.2a).
- Unowned placeholders can only come from `admin_create_player`, which requires **league-scoped admin** and adds the player to that league only (H2.7). Refused for ordinary players (H2.3), scorekeepers (H2.4), another league's organizer (H2.5) and anon (H2.6).
- The dev seed no longer uses the flag.

## 3. Cross-league isolation

| Gap found in 0001–0007 | Fix in 0009 | Evidence |
|---|---|---|
| `players_public_read` exposed every directory-visible player to everyone | Listed only through a league the caller can view; inactive members stay listed (match history), archived members do not | H3.4, H3.19, H4.5, H4.6, C3 |
| `admin_set_league_member` could insert any player into the organizer's league, then expose their contact details | Can change the status of **existing** members only. New members arrive by invitation or as placeholders | H3.11, H3.12 |
| Sessions/matches could reference another league's venue, season, division, court or session | Trigger `private.enforce_same_league()` on `play_sessions`, `matches`, `session_courts`, `teams`, `team_members` (errcode 23514) | H3.13–H3.17 |
| Table-level UPDATE let an organizer move rows between leagues (`league_id`, `venue_id`, `season_id`) | Table-level UPDATE replaced with column grants that omit parent keys | H0.12, H3.18 |
| Registrations of a draft session were visible to members | Read policy now hides them unless staff | H5.3 |
| Organizers could cancel by direct `UPDATE status='cancelled'`, skipping notifications | Trigger refuses; must use `admin_cancel_session` | H10.1, H10.2 |

## 4. MVP defaults implemented

- `leagues.visibility` defaults to `members` (H0.1). Anon and signed-in non-members see zero rows in every table and view (H4.1, H4.2, C1–C3).
- `leagues.self_join_enabled` (default **false**): `join_league` refuses invitation-only leagues (H8.1).
- **Member invitations:** `create_member_invitation` (admin+, 60/day), `revoke_invitation` (owner for admin invites, admin+ for member invites), `accept_invitation` (single entry point). Tokens are 256-bit random, stored as SHA-256 only, expire after 7 days, single-use, and bound to the invited email (H8.6–H8.14). Re-inviting the same email supersedes the earlier token (H8.7). `accept_admin_invitation` remains as a compatible alias.
- Owner role can never be granted by invitation (H8.5), and accepting an admin invite can never demote an owner.

## 5. Other hardening

- **Audit log:** `TRUNCATE` blocked by a statement trigger (UPDATE/DELETE were already blocked). Verified even for the `postgres` role (H0.13, H0.14).
- **GraphQL:** `pg_graphql` dropped (the app uses only REST). Hosted projects enable it by default; the drop is wrapped so a permissions difference raises a warning instead of failing the migration. Must be re-checked on the dev project (see 13).
- **Environment marker:** `private.environment` (one row: local / development / production + project ref). A `production` marker can never be changed or removed. Used by the seed guard (see 08).
- **FK indexes** for columns used by RLS and the same-league trigger (performance advisor).

## 6. Review checklist (brief §Hardening)

| Item | Status | Evidence |
|---|---|---|
| SECURITY DEFINER ownership | All owned by `postgres` | H0.2 |
| Pinned `search_path` | Every SECURITY DEFINER function has `search_path=""` | H0.3, T1 |
| Schema-qualified references | All function bodies use `public.` / `private.` / `extensions.` / `auth.` | Code review + empty search_path makes unqualified references fail at runtime |
| Default function privileges | Revoked from PUBLIC before any object exists (0001); no public function executable by PUBLIC | H0.4 |
| Anonymous administrative functions | None: anon can execute **no** public RPC | H0.5, D2 |
| Arbitrary SQL execution RPC | None: no public function uses dynamic SQL | H0.6 |
| Direct table grants | No anon writes; no direct writes to roles, membership, official scores | T1, H0.11, D6, D7, D9 |
| Column permissions | `players.user_id`, `admin_invitations.token_hash` not selectable | H0.10, B5, B6 |
| Cross-league access | See §3 | H3.* |
| View security | All 5 views `security_invoker`; none leaks across leagues | H0.7, H17.1, H17.2 |
| Audit log integrity | Append-only incl. TRUNCATE | H0.13, H0.14, T7 |
| Private schema exposure | Not in exposed schemas; no table readable; 406 over HTTP | H0.8, B1–B3 |
| Role escalation | Self-promotion refused at DB and API | N3, D6, D7, H8.5 |
| Rate limits | Enforced per user and action | H15.1, H15.2 |
| Service-role credentials in browser code | Refused at runtime by the adapter and absent from build output | F6, F7, N8 |

## 7. Intentional behaviour to confirm with Shawn

- **Stats privacy preference** hides a player's personal stat pages (career stats, partners, head-to-head) from other members, but **league standings still list them** (a members-only league record) (H7.2, H7.2b).
- **Scorekeepers cannot read members' contact details**; owners/admins of a shared league can (H6.1, H6.4).
- **Inactive members** remain visible to members so match history keeps names; **archived** (removed) members disappear from the directory.
