# 13 · Readdy Source Synchronization

> **Status update (BD-TUD-002, Dec 10, 2026):** Some statements below are out of date. The `Aoeauthority/usualdinks` repo now exists (created by Shawn) and this work is in **draft PR #1, not merged**. The "29 checks" were 26 SQL assertions + 1 concurrency scenario + 1 secret-scan script + 1 parity comparison, run on plain PostgreSQL 16 (not Supabase). Leagues now default to members-only and invitation-only, and the placeholder-player session flag was replaced (migration 0009). Also: a snapshot workflow stored in the frontend repo does not survive a Readdy Push (verified); backups now live in `usualdinks`. See `docs/BD-TUD-002/12_SOURCE_CONTROL_AND_RECOVERY.md` and `docs/BD-TUD-002/01_ARCHITECTURE_RECONCILIATION.md` §3.

BD-TUD-001B · December 10, 2026

## 1. Facts this rests on (verified)

- A Readdy **Push replaces the whole `main` branch** of the connected repo (Readdy docs; 001A handoff).
- Readdy's GitHub integration **creates a new repo**. Its docs describe no way to bind to an existing repo such as `usualdinks`.
- `usualdinks` `main` currently holds only a README and `.gitignore`. All architecture work is on `bd-tud-001/architecture-and-migrations`.

## 2. Answer: yes, keep two repositories

If Readdy were ever pointed at `usualdinks`, its first Push would replace `main` with the frontend and delete `docs/` and `supabase/`. Branch protection cannot fix that: it would just make Readdy's Push fail. File-level tricks (Readdy pulling first) depend on a human remembering every time. **Separate repos make the overwrite impossible rather than unlikely.**

| Repository | Single writer | Holds |
|---|---|---|
| **Frontend** (created by Readdy, private, auto-named; can be renamed on GitHub to `usualdinks-web` after confirming Readdy still syncs) | Readdy (Push) | The React app |
| **`Aoeauthority/usualdinks`** | Claude Code (PRs, owner approval) | Supabase migrations, functions, tests, seed, contract/adapter source, docs |

## 3. Safe process to import Readdy Version 2

1. **Do not connect Readdy to `usualdinks`.** In Readdy: Connects → GitHub → select the **Aoeauthority** account → **Create Repository** (needs Readdy Pro or higher). Then **Push** Version 2.
2. Tell Claude Code the new repo name. Claude Code attaches it **read-only** and verifies it matches the zip export (same 106 files, plus any v2 docs).
3. Claude Code adds **one** file there by PR: `.github/workflows/snapshot.yml`, which saves the previous `main` as `snapshot/<date>-<sha>` on every push. Shawn then clicks **Pull** in Readdy immediately so Readdy's version contains it. **Verification step:** after the next Readdy Push, confirm the workflow file survived and a snapshot branch was created. If Readdy strips `.github/`, fall back to a scheduled mirror job in `usualdinks` that snapshots the frontend repo daily.
4. Until Readdy Pro is available: the frontend stays in Readdy. Claude Code works from zip exports (read-only) and delivers integration files for Readdy to apply.

## 4. Preventing overwrites of backend work

- Backend files never live in the frontend repo, so a Readdy Push has nothing of ours to delete.
- The frontend-integration files Claude Code authors (`src/lib/supabase.ts`, `src/data/adapters/supabase.ts`, async `repository.ts` / `useClubData.ts`) are kept **canonically in `usualdinks/contract/frontend/`** and applied in Readdy. If a Readdy Push ever loses them, they are re-applied from `usualdinks`. Nothing is lost.
- The snapshot workflow keeps every prior `main`.

## 5. Ownership policy

| Area | Owner | Others may |
|---|---|---|
| Pages, components, styles, copy, routes, assets | Readdy | Read |
| `src/lib/supabase.ts`, `src/data/**`, `src/hooks/useClubData.ts` | Claude Code authors in `usualdinks`, Readdy applies verbatim | Readdy must not edit independently |
| DB schema, RLS, RPCs, Edge Functions, tests, CI, docs | Claude Code (`usualdinks`) | Readdy must not create tables or policies via its Supabase integration |
| Approvals, merges, production changes | Shawn | — |

Rule for every Build Day task: it names exactly one repo it changes.

## 6. Before merging the architecture PR

Merging is safe now. `usualdinks` will never receive a Readdy Push, so `main` can be protected (PR + CI required) right after merge.
