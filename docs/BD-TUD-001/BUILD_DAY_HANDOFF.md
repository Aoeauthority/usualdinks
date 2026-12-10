# BUILD DAY HANDOFF · BD-TUD-001 (+001A and supplemental)

> **Status update (BD-TUD-002, Dec 10, 2026):** Some statements below are out of date. The `Aoeauthority/usualdinks` repo now exists (created by Shawn) and this work is in **draft PR #1, not merged**. The "29 checks" were 26 SQL assertions + 1 concurrency scenario + 1 secret-scan script + 1 parity comparison, run on plain PostgreSQL 16 (not Supabase). Leagues now default to members-only and invitation-only, and the placeholder-player session flag was replaced (migration 0009). See `docs/BD-TUD-002/01_ARCHITECTURE_RECONCILIATION.md` §3.

December 10, 2026 · Claude Code → Shawn / ChatGPT (PM)
Legend: **[V]** verified from source, vendor docs or tool output · **[A]** assumption or estimate

## 1. Current project status
Architecture is complete and ready for approval. Frontend 001A exists in Readdy (saved version 2 = 001A + docs) **[V]**. There is no backend, auth or persistent data **[V]**. Proposed schema, RLS, RPCs, seed and tests are written and pass locally (29/29) **[V]**. **Nothing has been deployed or created** in Supabase, DNS, Hostinger or GitHub **[V]**.

## 2. Existing source and infrastructure
- Frontend: React 19.1 / TS 5.8 / Vite 8 / Tailwind 3.4 / react-router 7.6 / Recharts. Build `npm run build` → `out/`. SPA rewrite needed. Global noindex **[V]**.
- Unused dependencies: supabase-js 2.57.4 (will be used), firebase, Stripe React, lucide-react, i18next (inactive) **[V]**.
- Data seam: `src/data/repository.ts` → `useClubData()`. Stats are pure in `src/lib/stats.ts` **[V]**.
- GitHub: no Usual Dinks repo. Empty `readdy-4c1bcc` / `readdy-bd327d` are Readdy leftovers **[V]**.
- Supabase: Pro org shared with AoEAuthority, permitearly, SwimNook and pickleball-today (an unrelated news site; do not reuse) **[V]**.
- Domain/DNS/SSL/Hostinger plan: **not verifiable from here**. Code says `theusualdinks.com` **[V]**, brief says `usualdinks.com`.

## 3. Recommended architecture
Static Readdy React build on Hostinger + dedicated Supabase project (Postgres with RLS, Auth, Edge Functions for email, account deletion and the contact form) + Resend SMTP + Cloudflare Turnstile. Dev = free Supabase org + local CLI. Prod = existing Pro org. Two repos, one writer each. Details in `02`.

## 4. Estimated monthly cost
≈ **$10–12/mo** new spend: Supabase Micro $10 **[V]** + domain ≈ $1–2 **[A]**. Optional Readdy Pro $40 **[V]** for GitHub sync. An isolated Supabase org would cost $25/mo **[V]**. See `11`.

## 5. Database schema
24 tables (+2 deferred rating tables) + 5 derived views across leagues, seasons, divisions, venues/courts, play sessions, registrations (RSVP + waitlist + attendance in one row), matches, participants, official games, submissions, confirmations, notifications, audit log, roles, invitations, private contact, preferences. Ratings tables are deferred. Statistics are **computed, not stored**, and mirror `stats.ts` exactly. See `03` (with ERD) and `migrations/`.

## 6. Authentication approach
Supabase Auth: email + password with required verification, magic link, password reset, Turnstile, leaked-password check, MFA for platform admins, self-service deletion (anonymises match history). Google sign-in is optional. Roles come only from DB tables, never from JWT metadata. Existing `/sign-in`, `/profile`, `/settings` routes are kept. See `04`.

## 7. Security model
Default grants revoked before any table exists, RLS on every table, column-level grants, zero anon-executable functions, all privileged writes via `SECURITY DEFINER` RPCs with pinned `search_path`, helpers in an unexposed `private` schema, append-only audit log, DB rate limits, service key only in Edge Function secrets, CI secret scan. Every item maps to a test. See `08`.

## 8. MVP feature scope
Accounts and profiles, organizer role and invitations, session scheduling/duplication/cancellation, RSVP with capacity and auto-promoting waitlist, check-in, manual match creation per round with derived byes, score submit → opponent confirm/dispute → organizer resolve/correct, standings, player stats/partners/H2H, in-app and email notifications, contact form. **Not in the MVP:** ratings, recurring series, auto pairing, payments, multi-club UI. See `06`.

## 9. Implementation sequence
1 Foundation → 2 Accounts and profiles → 3 Organizer and sessions/RSVP → 4 Match day (attendance, courts, scoring) → 5 Standings and stats → 6 Launch readiness (audit, E2E, legal, prod, pilot, then remove noindex). Each 001A limitation is mapped to a phase in `10`.

## 10. Tasks ready for Claude Code
- Scaffold `usualdinks` (Supabase CLI, migrations 0001–0007, seed, pgTAP port of the 29 checks, GitHub Actions CI)
- Apply to a **free dev** Supabase project, then run the Security Advisor
- Write the data adapter (`src/lib/supabase.ts`, `src/data/adapters/supabase.ts`, async `repository.ts` / `useClubData.ts`) mapping DB rows → the existing `Player`/`Session`/`Match` view models
- Frontend-repo snapshot Action + N8 secret scan + build/lint/type-check CI (once the Readdy repo exists)
- Edge Functions: `send-notification-emails`, `delete-account`, `contact-form`

## 11. Tasks ready for Readdy
- Add a `.gitignore` before the first GitHub Push
- Loading, empty and error states for every data page (data becomes async)
- `/sign-in` real forms (password, magic link, sign-up tab), `/auth/callback`, `/auth/reset`, `/onboarding`, real `/profile` and `/settings`
- Dashboard "Action needed: confirm or dispute score" card, waitlist badge and position, cancelled-session banner
- New `/organizer/*` screens: sessions, roster and check-in, courts and rounds, match entry, disputes queue, invitations
- Favicon, og:image, real logo. **Keep noindex** until launch approval
- Rule: do not edit `src/lib/supabase.ts`, `src/data/**`, `src/hooks/useClubData.ts`, and do not create tables or policies through Readdy's Supabase integration

## 12. Hostinger configuration requirements
Confirm the plan name (Premium has no daily backups **[V]**). Attach the confirmed domain, enable free SSL and force HTTPS, upload `out/` (CI over SFTP recommended), commit `.htaccess` (SPA fallback, cache headers, CSP/HSTS), and keep existing MX records. Planned DNS: A `@` → Hostinger, `www` CNAME, Resend records on `send.`, DMARC. **None applied.** See `09`.

## 13. Decisions requiring Shawn's approval
1. **Which domain** is owned and primary (`theusualdinks.com` vs `usualdinks.com`).
2. Approve the recommended architecture (Hostinger static + Supabase + Resend).
3. Approve creating `usual-dinks-dev` (free org, $0) now, and `usual-dinks-prod` (+$10/mo) at Phase 6.
4. Keep Usual Dinks in the shared Pro org (cheaper) or give it its own org ($25/mo, isolated)?
5. Create the `usualdinks` repo + grant Claude access. Confirm the Readdy plan, and whether to upgrade to Pro ($40/mo) for GitHub sync.
6. Adopt the provisional standings (win %, avg diff, min 3) as official, with **shared ranks for exact ties**?
7. Defer ratings to after launch (recommended). Never use "DUPR".
8. Unconfirmed scores: organizer action only (default) or auto-finalize after 48h?
9. Self-join for players with a link (default), or organizer approval?
10. Signed-out `/dashboard`: keep the demo preview or redirect to `/sign-in`?
11. Optional removal of the unused firebase/Stripe/lucide packages (dependency change).
12. Offer Google sign-in at launch?

## 14. Remaining blockers
- Domain unverified (blocks DNS, auth redirect URLs, email domain).
- No `usualdinks` repo yet. My GitHub access can't create repos (HTTP 403).
- Readdy plan unknown (GitHub sync needs Pro+). Readdy project ID and preview URL are not in the source.
- Hostinger plan and DNS zone not visible to me.
- Approval needed before creating any Supabase project.

## 15. Recommended next assignment: **BD-TUD-002 · Backend foundation (dev only)**
**Goal:** the Readdy preview renders from a real, secured database instead of mock arrays, with zero visual change.
**Prerequisites:** decisions 2, 3 and 5. The domain decision is not needed yet.
**Scope:**
1. Populate `Aoeauthority/usualdinks`: Supabase CLI project, migrations 0001–0007, dev seed, pgTAP versions of all 29 checks, CI (reset + test on every PR), the BD-TUD-001 docs.
2. Create `usual-dinks-dev` (free org). Apply migrations, run the Security Advisor (zero errors), load the demo seed.
3. Deliver the data adapter + async `getClubData()` behind `VITE_DEMO_MODE`, with a parity test proving standings and stats are identical to the mock version.
4. Hand Readdy the exact files to apply, plus the loading/error-state request.
5. Add the frontend snapshot Action and secret-scan CI once the Readdy repo exists.

**Out of scope:** production project, DNS, Hostinger deploy, auth UI, paid services.
**Done when:** CI is green, the dev advisor is clean, and the Readdy preview pointed at dev shows the same pages as today.
