# BD-TUD-002 · Supabase Development Environment and Database Foundation (proposal)

> **Status update (BD-TUD-002, Dec 10, 2026):** Some statements below are out of date. The `Aoeauthority/usualdinks` repo now exists (created by Shawn) and this work is in **draft PR #1, not merged**. The "29 checks" were 26 SQL assertions + 1 concurrency scenario + 1 secret-scan script + 1 parity comparison, run on plain PostgreSQL 16 (not Supabase). Leagues now default to members-only and invitation-only, and the placeholder-player session flag was replaced (migration 0009). See `docs/BD-TUD-002/01_ARCHITECTURE_RECONCILIATION.md` §3.

Prepared December 10, 2026 for approval. **Dev only:** no production project, no paid infrastructure, no DNS, no deploy.

## Objective
Stand up a free Supabase **development** project, apply the approved migrations 0001–0007, load the dev demo seed, and prove the security model through the real Supabase API. Then deliver the data adapter so the Readdy preview can render from the database with zero visual change.

## 1. Required owner actions (Shawn)
1. Approve this assignment and merge PR #1 (architecture), or approve it with changes.
2. In Supabase, **create a new free organization** (e.g. "Usual Dinks") with you as the only member. This keeps dev out of the Pro org that holds AoEAuthority. Free orgs cost $0. The limit is 2 active free projects per account.
3. Either create the project yourself (name `usual-dinks-dev`, region **us-east-1**, strong DB password kept in your password manager, not sent to Claude), or tell Claude Code to create it via the connector in the new free org.
4. Add GitHub Actions secrets on `usualdinks`: `SUPABASE_ACCESS_TOKEN` (personal access token), `SUPABASE_DEV_PROJECT_REF`, `SUPABASE_DEV_DB_PASSWORD`. Claude Code never sees their values.
5. Optional now, required by Phase 2: a free Resend account and a Cloudflare Turnstile site key.

## 2. Project configuration (dev)
- Exposed API schemas: `public` only. Disable **pg_graphql** (unused).
- Auth: email provider ON, **Confirm email ON**, secure email change ON, minimum password 10, anonymous sign-ins OFF, phone OFF.
- Site URL `http://localhost:3000`. Redirect URLs `http://localhost:3000/auth/callback` plus the Readdy preview origin.
- Realtime: no tables in the publication. Storage: no buckets.
- Built-in Supabase email is acceptable for dev (low rate limits). Resend comes in Phase 2.

## 3. Free-tier suitability
| Limit (verified Free plan) | Need in dev | OK? |
|---|---|---|
| 500 MB database | < 5 MB | ✅ |
| 50,000 MAU | < 20 | ✅ |
| 5 GB egress | negligible | ✅ |
| Pauses after 1 week idle | Acceptable for dev. Resume in the dashboard | ⚠️ minor |
| No automatic backups | Dev data is reproducible from migrations + seed | ✅ |
| Shared CPU | Fine for tests | ✅ |

**Not suitable for production** (pausing, no backups). Production stays a Phase 6 decision.

## 4. Migration order
Local first (`supabase start` → `db reset` → tests), then dev via `supabase db push`, in order:
`0001 foundation_and_privileges` → `0002 players_leagues_roles` → `0003 venues_seasons_sessions` → `0004 matches_and_scoring` → `0005 notifications` → `0006 rpc_functions` → `0007 stats_views`. Plus a new **`0009 hardening`** with the two fixes from the test review (DB email-verified guard on player write RPCs; tighter placeholder-player trigger). `deferred/0008_ratings` is **not** applied.

## 5. Authentication configuration to verify
Sign-up → confirmation email → session only after confirming. Password reset. Magic link. Redirects outside the allow-list rejected. Bootstrap Shawn as platform admin with one reviewed SQL statement (documented, run by Shawn in the SQL editor).

## 6. Development seed data
`supabase/seed/seed_dev_demo_league.sql`: the 001A demo dataset (9 fictional players, 4 sessions, 18 final matches) as real rows. It refuses to run if any non-`@example.test` user exists. Plus 4 test accounts (`player1..3@example.test`, `organizer@example.test`) created through the Auth admin API in a CI-only script, used by the API tests.

## 7. Security verification
1. Port all 26 SQL tests + N7 concurrency to **pgTAP** (`supabase/tests/*.test.sql`). CI runs `supabase db reset && supabase test db` on every PR.
2. Add the locally testable gaps from `12_DATABASE_TEST_REVIEW.md` §2B.
3. **API-level suite** against dev (Node script, supabase-js, no new frontend dependency): for anon / player / organizer, attempt every table read/write and every RPC. Assert 401/403/empty where expected. Include tampered and expired JWTs, `private` schema RPC → 404, and the GraphQL endpoint disabled.
4. Supabase **Security Advisor and Performance Advisor: zero errors** (warnings reviewed and documented).
5. Re-run the T1 privilege audit against dev (catches dashboard-created objects).

## 8. Frontend adapter (handed to Readdy, not pushed)
`contract/frontend/`: `src/lib/supabase.ts`, `src/data/adapters/supabase.ts`, async `getClubData()` + `useClubData()` behind `VITE_DEMO_MODE`, with a parity test proving that standings and stats from the dev DB equal the mock version. Plus a short instruction for Readdy (apply files verbatim, add loading/error states).

## 9. Acceptance criteria
- [ ] PR merged. `main` protected (PR + green CI)
- [ ] `usual-dinks-dev` exists in a **free** org. Settings match §2 (screenshot or config export in `docs/`)
- [ ] Migrations 0001–0007 + 0009 applied to dev **from CI**, not by hand. `supabase migration list` matches the repo
- [ ] pgTAP suite (≥ 26 + gaps) and the concurrency test green in CI
- [ ] API-level authorization suite green against dev
- [ ] Security Advisor: 0 errors
- [ ] Seed loaded in dev only. Seed refuses on a DB with real users (tested)
- [ ] Sign-up/confirm/reset/magic-link verified manually on dev
- [ ] Adapter delivered. Parity test green. The Readdy preview (if connected to dev) looks identical to today
- [ ] No secrets in either repo (N8 + gitleaks green)

**Out of scope:** production project, paid plans, DNS, Hostinger deploy, auth UI, Edge Functions (Phase 2–3), ratings.
