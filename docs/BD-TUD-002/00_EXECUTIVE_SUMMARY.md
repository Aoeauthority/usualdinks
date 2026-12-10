# 00 · Executive Summary: BD-TUD-002

**Secure Supabase Development Environment and Database Foundation** · December 10, 2026 · Claude Code

## Outcome

The backend is hardened and fully tested **locally on the real Supabase stack**, with CI, a guarded seed, and the frontend adapter ready. **The remote dev project was not created or touched**: the `Usual Dinks` organization doesn't exist yet and remote deployment isn't approved. Nothing paid, nothing in production, no DNS, no Hostinger, no publishing, no real data, no emails, nothing merged.

## What was delivered (draft PR #2)

- **Migration 0009** (new; 0001–0007 unchanged; 0008 still deferred): email verification enforced in the database, placeholder players no longer authorized by a session flag, cross-league leaks closed, invitation-only and members-only defaults, audit log TRUNCATE guard, environment marker, GraphQL removed, FK indexes.
- **Tests on the real local Supabase stack**, reported by category in 04: 26 + 109 SQL assertions, 2 concurrency races, 129 real HTTP/JWT authorization checks, 13 seed-guard checks, 20 frontend-contract checks, statistics parity (0 mismatches), 4 rollback/re-apply checks, 8 backup/recovery checks, security advisor (0 findings), secret scans.
- **CI**: every PR runs all of the above in a throwaway local stack with no secrets; Gitleaks over full history. A **manual, approval-gated** dev deploy that needs only a one-project database connection string (no account-wide token).
- **Dev seed**: the 001A dataset + test accounts + a second fictional league, refusing to load unless an explicit environment marker, target and allow-listed project ref all agree.
- **Frontend adapter** (`contract/frontend/`): async repository + Supabase adapter producing the existing 001A view models. Demo mode is explicit and impossible in production builds; failures never fall back to demo data.
- **Frontend backup** that lives outside the repo Readdy pushes to, verified against a simulated Readdy overwrite.

## Security findings fixed in 0009

1. Unverified accounts could write (DB layer). 2. Anyone could create an unowned player by setting a session flag. 3. Player directory was global across leagues. 4. An organizer could pull another league's player into their league and read their contact details. 5. Sessions/matches could reference another league's venue, season, court or session. 6. Rows could be moved between leagues by UPDATE. 7. Draft-session registrations visible to members. 8. Cancelling by direct UPDATE skipped notifications. 9. Audit log could be TRUNCATEd.

## Decisions for Shawn

1. Approve the architecture and the MVP defaults (01 §2), including three behaviours in 02 §7 (stats privacy vs standings; who sees contact details; inactive vs archived members).
2. Approve creating the free org `Usual Dinks` and project `usual-dinks-dev` (US East) and send me the org slug and project ref.
3. Set up the GitHub `development` environment and secret (07 §3). Never paste secret values into chat.
4. Review and approve PR #1, then PR #2 (both drafts).

## Recommended next: BD-TUD-003

Deploy to `usual-dinks-dev` and verify it remotely (advisors, the HTTP authorization suite against dev, Shawn's email tests); have Readdy apply the adapter against dev; build the auth UI (sign-up, verify, sign-in, invitation acceptance) with Turnstile. See `BUILD_DAY_HANDOFF.md`.
