# 01 · Architecture Reconciliation

BD-TUD-002 · December 10, 2026 · Claude Code

## 1. Architecture (still pending Shawn's approval)

| Layer | Choice | BD-TUD-002 status |
|---|---|---|
| Frontend | React/TypeScript built in Readdy, static build | Unchanged. Adapter ready in `contract/frontend/` |
| Hosting | Hostinger static hosting | Nothing deployed |
| Database / Auth | Supabase Postgres + Auth | Built and tested on the local stack; dev project not created |
| Server logic | Postgres RPCs now; Edge Functions only when required (email, account deletion) | No Edge Functions yet |
| Email | Resend, later | Not configured; no emails sent |
| Bot protection | Cloudflare Turnstile in the auth phase | Not yet |
| Repos | Separate frontend (Readdy) and backend (`usualdinks`) | Backend repo exists; frontend repo not yet |
| Dev infrastructure | Free Supabase org `Usual Dinks`, project `usual-dinks-dev`, US East | **Not created yet.** No paid infrastructure created |

## 2. MVP defaults (pending confirmation) and where they are implemented

| Default | Implemented | Configurable? |
|---|---|---|
| Rotating-partner doubles | `play_sessions.play_style` default `rotating_partners` | per session |
| One game to 11, win by 2 | `leagues.default_scoring_rules` → snapshot on each match; enforced by `validate_games` | per league / season / match |
| Win % then average point differential | `v_season_standings` ordering | ordering is code (view); constant in 001A |
| Minimum 3 games | `leagues.standings_min_games` = 3 | per league |
| **Shared ranks for exact ties** | `rank()` in the view (H16.1) | — (001A must be updated, see 10) |
| Opponent confirms; organizer resolves disputes; **no automatic finalization** | `respond_to_score_submission`, `admin_record_match_score`; nothing finalizes on a timer | — |
| **Invitation-based membership** | 0009: `self_join_enabled` default false, member invitations | per league |
| Automatic waitlist promotion | `promote_from_waitlist` on cancellation (H12.2) | — |
| **Members-only visibility** | 0009: `visibility` default `members` | per league |
| Signed-out dashboard → sign-in | Frontend (Readdy) behaviour; the adapter returns `unauthorized`/`not_found` for signed-out visitors | — |
| Ratings, payments, Google sign-in deferred | 0008 kept outside the active directory; no payment tables; Google provider off | — |
| No commercial multi-club expansion | Multi-league schema exists only for isolation correctness; no billing, no self-serve league creation (platform admin only) | — |

## 3. Corrections to BD-TUD-001 statements

The BD-TUD-001 files were written before the repository existed. Each correction below was also added as a dated note at the top of the affected file.

| BD-TUD-001 said | Correct as of Dec 10 (BD-TUD-002) |
|---|---|
| "No `usualdinks` repo yet" / "Create the `usualdinks` repo" | Shawn created **private** `Aoeauthority/usualdinks`. Claude Code's GitHub access cannot create repos (HTTP 403), so Shawn did it. |
| PR status not stated | **PR #1** (BD-TUD-001 architecture) is a **draft, not merged**. BD-TUD-002 is **draft PR #2**, stacked on PR #1's branch. |
| "Source not available" (BD-TUD-001 before 001A) | The 001A source **is available** (zip export `project-16738640.zip`, Version 2) and was inspected. No frontend GitHub repo exists. |
| "All **29 checks pass** on a local Postgres" | That figure mixed categories. Correct breakdown for BD-TUD-001: **26 SQL assertions**, **1 concurrency scenario (N7)**, **1 secret-scan script (N8)**, **1 standings parity comparison**, plus manual rollback to zero. They ran on plain PostgreSQL 16 with an auth stub, **not** on Supabase. BD-TUD-002 re-ran the 26 SQL assertions and N7 on the real local Supabase stack (all pass) and added the categories in 04. |
| "pgTAP port" planned | Kept as plain SQL assertion scripts (see 04 §5). |
| Placeholder players protected by a session flag | That was an authorization weakness; replaced in 0009 (see 02 §2). |
| Leagues `public` by default with self-join | Now **members-only** and **invitation-only** by default (0009). |
| Snapshot workflow inside the frontend repo | Would not survive a Readdy Push (verified, SC5); backups now live in `usualdinks` (see 12). |
| Dev Supabase project "to be created" | Still **not created**; blocked on Shawn (org + project + approval). |

## 4. Completed vs pending infrastructure

| Item | State |
|---|---|
| Backend repo, branches, PRs | Done (PR #1 draft, PR #2 draft) |
| Local Supabase development and full test run | Done |
| CI workflows | Committed; first GitHub run on PR #2 |
| GitHub environment `development` + secret | **Pending Shawn** (07 §3) |
| Supabase org `Usual Dinks` + `usual-dinks-dev` | **Pending Shawn** |
| Remote migrations, advisors, dev API tests | Pending the two items above |
| Frontend repo (Readdy) and snapshot backup | Pending Readdy Pro decision |
| Hostinger, DNS, production | Out of scope; untouched |
