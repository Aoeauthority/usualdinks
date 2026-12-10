# 00 · Executive Summary: BD-TUD-001

> **Status update (BD-TUD-002, Dec 10, 2026):** Some statements below are out of date. The `Aoeauthority/usualdinks` repo now exists (created by Shawn) and this work is in **draft PR #1, not merged**. The "29 checks" were 26 SQL assertions + 1 concurrency scenario + 1 secret-scan script + 1 parity comparison, run on plain PostgreSQL 16 (not Supabase). Leagues now default to members-only and invitation-only, and the placeholder-player session flag was replaced (migration 0009). See `docs/BD-TUD-002/01_ARCHITECTURE_RECONCILIATION.md` §3.

**The Usual Dinks: Infrastructure and Backend Architecture** · December 10, 2026 · Claude Code
Scope: research, source inspection and planning only. **Nothing was created, purchased, published or changed** in Supabase, DNS, Hostinger, Readdy or any existing GitHub repository.

## Where things stand

- **Frontend (verified from Shawn's Readdy export):** React 19 + Vite 8 + TypeScript + Tailwind SPA with 16 routes. All data comes through one seam (`getClubData()`), and all statistics are pure functions. There is no backend, auth or persistence. Sample data is 9 fictional players, 4 sessions and 18 matches. It is a clean, well-structured starting point. Nothing needs redoing.
- **Club (verified from source):** about 20 players, Central Florida, Saturday rotating-partner doubles, one game to 11 win-by-2, provisional standings by win % then average point differential (minimum 3 games).
- **Domain: unconfirmed.** The code says **theusualdinks.com**, the brief says **usualdinks.com**. Shawn must check Hostinger before any DNS work.
- **GitHub:** Readdy can't attach to a pre-made repo, and my access can't create repos. Shawn creates `Aoeauthority/usualdinks` (backend), and Readdy creates its own frontend repo.

## Recommendation

**Readdy React app as a static site on the Hostinger plan Shawn already has, plus one dedicated Supabase project (Postgres, Auth, Edge Functions), plus Resend for email.** No custom servers, no microservices, no Firebase, no new frontend dependencies (`supabase-js` is already installed).

- **Cost:** about **$10–12/month** new spend (Supabase Micro in the existing Pro org, $10 verified, plus domain renewal, estimated). Dev runs on a free Supabase org. Readdy Pro ($40/mo, verified) only if GitHub sync is wanted.
- **Security:** RLS on every table, Supabase's default grants revoked, all privileged writes through audited server functions, no service key in the browser. Designed directly against the AoEAuthority failure modes.
- **Source control:** two repos with one writer each. Readdy owns the UI. Claude Code owns backend, tests and contract. A snapshot Action makes a Readdy overwrite recoverable.

## What was produced

13 documents, an ERD, **8 proposed migrations + rollbacks + dev seed**, and an automated test suite. All **29 checks pass** on a local Postgres, including every negative test Shawn asked for:

- Anon admin writes are blocked.
- Players can't edit others' private data, grant themselves roles, or alter unrelated matches.
- Duplicate submissions are safe, and unconfirmed results stay out of standings.
- **24 concurrent sign-ups cannot exceed capacity.**
- No service-role keys appear in the frontend.
- DB standings match the frontend's own algorithm exactly.

## Decisions needed from Shawn (details in `BUILD_DAY_HANDOFF.md` §13)

1. Which domain is owned and primary.
2. Approve the architecture and about $10/mo Supabase spend, and approve creating the dev (free) and prod projects.
3. Create the `usualdinks` repo (steps provided) and confirm the Readdy plan.
4. Confirm the provisional standings rules as official, and whether exact ties share a rank.
5. Defer ratings (recommended), and decide whether unconfirmed scores auto-finalize after 48h.

## Next

**BD-TUD-002 · Backend foundation (dev only):** scaffold `usualdinks`, apply migrations to a free dev project, port tests to CI, and deliver the Supabase data adapter so Readdy's preview renders from the real database. No production, DNS or paid steps.
