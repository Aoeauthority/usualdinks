# 10 · Implementation Roadmap

Ordered by Shawn's priority list: secure auth → profiles → organizer permissions → scheduling → RSVP → attendance and courts → match creation → score submission and confirmation → standings → stats. Each phase ends with something the real club can use or test. Multi-tenant commercial features are deliberately absent.

## 001A limitations → where they are fixed

| Limitation (001A) | Fix | Phase |
|---|---|---|
| No persistent data | Supabase + migrations 0001–0007 | 1 |
| No authentication | Supabase Auth on the existing `/sign-in`, `/profile`, `/settings` | 1–2 |
| Dashboard hard-coded to `players[0]` | `get_my_profile()` → the signed-in player | 2 |
| No organizer interface | New `/organizer/*` routes (Readdy designs, RPCs exist) | 3–4 |
| Sessions can't be cancelled | `session_status.cancelled` + `admin_cancel_session` (notifies) + banner | 3 |
| RSVP is local state | `register_for_session` / `cancel_session_registration` (waitlist built in) | 3 |
| Byes inferred, not stored | **Kept derived**, now from stored attendance (present players minus on-court players per round). Exact once check-in exists. No table needed | 4 |
| Score entry disabled | `submit_match_score` → opponent confirm/dispute → staff resolve | 4 |
| Ranking ties don't share a rank | `v_season_standings` uses shared ranks for exact ties. `computeStandings()` gets the same one-line change (needs club OK) | 5 |
| No working contact form | `contact-form` Edge Function + Turnstile | 6 |
| Favicon, og:image, robots.txt, sitemap missing; global noindex | Assets via Readdy. **noindex kept until launch approval** | 6 |

## Phases

| Phase | Scope | Repo | Exit criteria |
|---|---|---|---|
| **1 · Foundation** (BD-TUD-002) | `usualdinks` repo scaffold (Supabase CLI, migrations 0001–0007, pgTAP port of all 29 checks, CI). Dev Supabase project + seed. Frontend repo snapshot Action. Data adapter + async `getClubData()` behind `VITE_DEMO_MODE` | backend (+ files for Readdy) | CI green. Dev DB passes the Security Advisor. Readdy preview renders identically from the **dev DB** with the demo seed |
| **2 · Accounts and profiles** | Auth config (SMTP via Resend, Turnstile, redirect URLs), `/sign-in` (password, magic link, sign-up), `/auth/callback`, onboarding, `/profile`, `/settings` (preferences), dashboard identity, platform-admin bootstrap, `delete-account` function, MFA for admins | both (Readdy: forms. Claude: auth wiring) | A real person signs up, verifies, completes a profile, joins the club, and sees their own dashboard |
| **3 · Organizer and sessions** | `/organizer` (sessions create/duplicate/publish/cancel, venues/courts, roster), admin invitations, persisted RSVP + waitlist, email notifications queue sender | both | Shawn schedules next Saturday. Players RSVP from their phones. Cancellation emails arrive |
| **4 · Match day** | Check-in/attendance, court assignment and round setup, manual match creation per round (client-side pairing suggestions), derived byes, player score submit → opponent confirm, disputes queue, staff correction | both | One full Saturday run end-to-end with real scores |
| **5 · Standings and stats** | Switch standings/stats reads to real data (keep `stats.ts`), shared ranks, parity test in CI, season selector, stats opt-out. **Ratings only if approved** (migration 0008) | both | Standings match hand-calculated results for a real session |
| **6 · Launch readiness** | Security audit (`08` §8), mobile and E2E tests (Playwright on the critical paths), legal pages reviewed, contact form, favicon/og/robots/sitemap, prod project + DNS + Hostinger deploy (all 🔐), private pilot for 4 Saturdays, **then** remove noindex | both | Pilot sign-off by Shawn |

## Parallel workstreams (no file conflicts)

| Stream | Owner | Touches | Can run alongside |
|---|---|---|---|
| A. Backend (migrations, RPCs, tests, functions, CI) | Claude Code | `usualdinks` only | everything |
| B. UI design for new screens (`/sign-in` forms, onboarding, `/organizer/*`, loading/empty/error states, disputes queue) | Readdy | Readdy-owned pages | A |
| C. Data adapter files | Claude Code writes in `usualdinks/contract/frontend/`. Readdy applies them | Only `src/lib/supabase.ts`, `src/data/**`, `src/hooks/useClubData.ts` | A, B (B must not edit those files) |
| D. Accounts and ops (domain check, Hostinger plan, Resend sign-up, Turnstile key, Readdy plan) | Shawn | dashboards | all |
| E. Legal copy (privacy/terms) | Shawn / reviewer | text only, delivered to Readdy | all |

## Deferred, deliberately

Ratings (Glicko-2), recurring session series, auto pairing/round-robin generator, auto-finalize timer, paid registration, push/SMS, profile photo uploads, multiple leagues UI, commercial tenancy/billing, season-over-season and "most improved" metrics (formula unapproved), PWA.
