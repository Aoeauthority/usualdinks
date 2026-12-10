# 13 · Remaining Security Gaps

BD-TUD-002 · December 10, 2026 · Claude Code

Ordered by priority. "Not testable locally" items are the ones to verify on `usual-dinks-dev`.

## 1. Must verify on the remote dev project (could not be tested locally)

| # | Gap | Why not tested | Plan |
|---|---|---|---|
| G1 | Hosted gateway behaviour without an `apikey` | The local CLI gateway treats a missing key as anon (A1 got 200 with 0 rows); hosted returns 401 | Re-run `tests/api/api_authz.mjs` against dev (needs a dev-only harness; see G6) |
| G2 | `pg_graphql` removal on hosted | Not installed locally | Check Database → Extensions after deploy; disable manually if the migration warned |
| G3 | Realtime exposure | Realtime container not running locally | No tables are in the `supabase_realtime` publication (B7). On dev, confirm the publication is empty and Realtime authorization is not enabled for any channel |
| G4 | Hosted auth settings (confirm email, redirect allow-list, anonymous/phone off) | Dashboard settings, not migrations | Apply 06 §3; Shawn's manual email tests |
| G5 | Security/Performance Advisors on the real project | Only the local advisor ran (0 security findings) | Run in dashboard after deploy; target 0 errors; document warnings |
| G6 | Running the HTTP authorization test against dev | It creates users through the Auth admin API, which needs a secret key | BD-TUD-003: a manually triggered job in the protected environment using a **dev-only** secret key, deleting its users afterwards; or Shawn runs it locally against dev |

## 2. Accepted risks / design decisions to confirm

| # | Item | Current behaviour |
|---|---|---|
| R1 | Password sign-in error reveals account state | GoTrue distinguishes "email not confirmed" from bad credentials; magic link with `create_user:false` reports when signups aren't allowed. Low risk for a ~20-member invite-only club |
| R2 | Contact details visible to league owners/admins | Owners/admins of any shared league can read a member's `player_private`; scorekeepers cannot |
| R3 | Standings include players who hid their stats | Hidden from personal stat pages only (H7.2b) |
| R4 | Inactive members remain in the member directory | So match history keeps names; archived members are hidden |
| R5 | Rate limits are per user, per fixed window, in Postgres | Adequate at club scale; not a DDoS control. Auth endpoints use GoTrue's own limits. Turnstile arrives with the auth UI |
| R6 | `rate_limits` rows are never pruned | Grows slowly; add a scheduled cleanup (pg_cron) later |
| R7 | The deploy credential is a full-power connection string for the dev DB | Blast radius = one free dev project; gated by environment approval (07) |

## 3. Not yet built (later Build Days)

- Auth UI (sign-up, sign-in, verify-email, invite acceptance pages) and Turnstile.
- Account deletion / data export Edge Function.
- Email notifications via Resend (no real emails sent in BD-TUD-002).
- Organizer UI for invitations, attendance, disputes. Dispute notifications link to `/organizer/matches/<id>`, a route that does not exist in 001A yet.
- Frontend repo CI (build, type-check, secret scan of `out/`), once Readdy creates the repo.
- Production project, backups/PITR decision, custom domain, DNS (all need Shawn's approval).

## 4. Performance advisor warnings (accepted)

- 6 × `multiple_permissive_policies` (`matches`, `match_games`, `players`, `session_courts`, `teams`, `team_members`): two permissive SELECT policies each (public read + participant/staff read). Merging them would save a few microseconds per row at this scale; kept separate for readability. Revisit if any query is slow.
- 9 × INFO `unindexed_foreign_keys` on audit-only columns (`created_by`, `granted_by`, `invited_by`, `accepted_by`, `finalized_by`).
- 34 × INFO `unused_index`: expected on an empty database.

## 5. Small code tidy-ups (no security impact)

- `respond_to_score_submission` returns text literals into a `match_status` (works; plpgsql_check warns).
- 001A pages have 5 pre-existing TypeScript errors (Readdy-owned; `vite build` doesn't type-check).
