# BD-TUD-002 · Build Day Handoff

December 10, 2026 · Claude Code → Shawn / ChatGPT (PM)
PR: **https://github.com/Aoeauthority/usualdinks/pull/2** (draft, stacked on draft PR #1; **do not merge without approval**)

## 1. Work completed

Local hardening, test expansion, CI preparation, guarded dev seed, frontend adapter, source-control backup, and all 15 deliverables. Everything was built and verified on the real local Supabase stack (CLI 3.6.0: Postgres 17, GoTrue, PostgREST, Kong). No remote or paid resource was created or changed.

## 2. Exact migrations added

- `supabase/migrations/20261210000900_security_hardening.sql` (+ `supabase/rollback/20261210000900_down.sql`)
- 0001–0007 unchanged. 0008 (ratings) remains in `supabase/deferred/`, not applied.

## 3. Tests passed and failed, by category (local run; details in 04)

| Category | Passed | Failed |
|---|---|---|
| SQL workflow suite (BD-TUD-001, ported to Supabase) | 26 | 0 |
| SQL hardening + multi-league suite | 109 | 0 |
| Concurrency: registration race (N7) | 1 scenario | 0 |
| Concurrency: confirm vs dispute race (N9) | 1 scenario | 0 |
| HTTP API authorization (real JWTs) | 129 | 0 |
| Seed safeguards | 13 | 0 |
| Frontend contract (type-check + unit) | 20 | 0 |
| Statistics parity | 0 mismatches (1 intentional difference: shared ranks) | 0 |
| Rollback / clean re-apply | 4 | 0 |
| Source-control backup / recovery | 8 | 0 |
| Supabase security advisor | 0 findings | — |
| Secret scan (repo + manual build-output scan) | clean | 0 |

Not tested (need the remote project): hosted gateway without apikey, hosted GraphQL/Realtime, dashboard auth settings, remote advisors, HTTP suite against dev (see 13 §1).

## 4. Security findings

Nine fixed in 0009 (see 00). Accepted risks and decisions to confirm: 13 §2. Performance advisor warnings documented: 13 §4.

## 5. Remote project status

**Not created.** My Supabase connection sees only the existing paid org (the one that also holds AoEAuthority). No org named `Usual Dinks` exists. No remote migration, seed or setting was applied.

## 6. CI status

Workflows committed: `backend-ci` (PRs), `deploy-dev` (manual, gated), `frontend-snapshot` (inert until configured). The first GitHub run (commit 4f10dae) exposed two CI-only bugs in the test runner itself (a relative output path and a quoted multi-word command); every test category had passed. After the fix, **`backend-ci` is green on PR #2** (commit b28d374): all 11 test categories PASS in GitHub Actions, and the Gitleaks full-history scan passes.

## 7. Credential requirements

- Dev deploy: **one** secret, `SUPABASE_DEV_DB_URL` (Session pooler string for `usual-dinks-dev` only), in GitHub environment `development` with Shawn as required reviewer, `main` only. **No personal access token.** If one is ever needed: a scoped PAT limited to that project, Migrations read-write, ≤ 90-day expiry. Never a legacy account-wide token (it reaches AoEAuthority).
- Optional later: `FRONTEND_READ_TOKEN` (fine-grained, frontend repo only, Contents read-only).
- Exact settings: 07 §3. Rotation: 07 §5.

## 8. Adapter status

Ready in `contract/frontend/` (8 files, no new dependency). Type-checks strictly; 19 unit checks pass; loads the seeded DB with identical statistics to the 001A demo. Readdy should apply it only once the dev project exists (11).

## 9. Remaining blockers

1. `Usual Dinks` free org + `usual-dinks-dev` project (Shawn).
2. Approval for remote deployment, plus org slug and project ref (Shawn).
3. GitHub `development` environment + secret (Shawn).
4. Readdy preview URL (for the auth redirect allow-list).
5. Domain confirmation (`theusualdinks.com` vs `usualdinks.com`), needed only before production callbacks.
6. Readdy Pro decision (frontend repo and backups).

## 10. Owner actions (Shawn)

1. Review PR #1, then PR #2. Approve or request changes. Neither is merged.
2. Confirm MVP defaults (01 §2) and the three behaviours in 02 §7.
3. Create org **Usual Dinks** (Free) → project **usual-dinks-dev** (US East, Free). Send the org slug and project ref.
4. Add the `development` environment, secret and variable exactly as in 07 §3.
5. Add the `main` branch ruleset (07 §3 step 2) after PR #1 merges.
6. Share the Readdy preview URL.

## 11. Recommended BD-TUD-003 scope

1. **Deploy and verify dev:** verify org/project identity and Free plan; run `deploy-dev`; set the environment marker; seed; dashboard auth settings (06 §3); Security + Performance Advisors (target 0 errors); run the HTTP authorization suite against dev with a dev-only key in the protected environment; confirm GraphQL disabled and Realtime publication empty.
2. **Readdy integration on dev:** Readdy applies the adapter files and the loading/error states; verify with the 11 §4 checklist; update `computeStandings()` for shared ranks.
3. **Auth UI:** sign-up, verify email, sign-in, magic link, password reset, invitation acceptance (`accept_invitation`), signed-out redirects; Turnstile; Shawn's manual email tests.
4. Frontend repo CI (build + type-check + secret scan of `out/`) once Readdy creates the repo; enable `frontend-snapshot`.
