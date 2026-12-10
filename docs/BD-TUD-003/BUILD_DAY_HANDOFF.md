# BUILD DAY HANDOFF: BD-TUD-003

**Project:** The Usual Dinks · **Date:** December 10, 2026 · **Agent:** Claude Code · **PM:** ChatGPT · **Owner:** Shawn
**PRs:** [#1](https://github.com/Aoeauthority/usualdinks/pull/1) → [#2](https://github.com/Aoeauthority/usualdinks/pull/2) → [#3](https://github.com/Aoeauthority/usualdinks/pull/3), all drafts, none merged.

## 1. Status
- **Local preparation: complete.** All tooling, tests, docs and the Readdy package are committed on `bd-tud-003/remote-dev-integration`.
- **Remote deployment: not started.** It is blocked on owner setup and authorization. This is by design: "Remote deployment requires the verified development project and explicit owner authorization."

## 2. Work completed
1. Reviewed PR #1 and PR #2: merge order, dependencies, migration order, CI, scanning, triggers, resets and credentials (01 §1).
2. Wrote the owner setup guide: organization, project, region, ref, pooler string, publishable key, auth settings, GitHub environment, secrets and variables, merge steps (`OWNER_SETUP_GUIDE.md`).
3. Built the fail-closed preflight and the `deploy-dev`, `seed-dev` and `verify-dev` workflows (01 §3–4).
4. Added a remote-safe test mode: real Auth and PostgREST with no service-role key, schema verification and fingerprint, auth and exposure checks, API concurrency (03).
5. Extended the seed with workflow states (04).
6. Built the frontend integration package and 5 Readdy prompts (05, 06).
7. Documented rollback and recovery, and verified failed-migration atomicity (07).
8. Widened the secret scanner's coverage to shell, SQL, Python, scripts and workflows.

## 3. Migrations
**No new migrations in BD-TUD-003.** These will be deployed: `20261210000100` … `20261210000700` and
`20261210000900_security_hardening`. Excluded: `supabase/deferred/20261210000800_ratings_phase5.sql`.

## 4. Tests by category (local; remote pending)
| Category | Passed | Failed |
|---|---|---|
| SQL workflow suite | 26 | 0 |
| SQL hardening suite | 109 | 0 |
| API authorization (incl. E1/E2 API concurrency, A6b, Z1) | 133 | 0 |
| Concurrency N7 / N9 (SQL roles) | pass (3 of 24 registered; 0 of 10 inconsistent) | 0 |
| Seed guard | 13 | 0 |
| Frontend contract (strict type-check + unit) | 24 | 0 |
| Statistics parity | 0 mismatches | — |
| Schema verification (rehearsal) | 22 | 0 |
| Auth and exposure (rehearsal) | 14 (+2 not run locally) | 0 |
| Seed contents (rehearsal) | 12 | 0 |
| Preflight refusals | 9 | 0 |
| Rollback | 4 | 0 |
| Source control | 8 | 0 |
| Security advisor | 0 findings | — |
| Secret scan / Readdy prompt freshness | PASS / PASS | — |

## 5. Security findings
- **The repository is public.** The first brief asked for a private one. History scans show no secret exposure. Decision card sent.
- **The secret scanner skipped `.sh`, `.sql` and `.py` files** and did not scan `scripts/` or `.github/`. This is fixed, and negative controls (a real-looking pooler URL, a non-local `postgres:postgres` URL) are caught.
- **The BD-TUD-002 `deploy-dev` would not have worked against the hosted project.** It used the deprecated `--db-url` without `--yes`, and the CLI 3.6 help says hosted changes accept only `--yes`. Its marker check would also have refused every run after the first, because nothing registered the marker. Both are fixed: `--remote=<url> --yes`, and the marker is registered after the first deployment.
- **Test fixtures cannot be cleaned up** because the audit log is append-only (a deliberate control). Remote test runs therefore leave tagged, fictional rows, and the dev project is treated as disposable (07 §4).
- **Free-plan limits to note.** Leaked-password protection is a paid feature: it is documented, not bought. Dev email reaches only organization members, which also guarantees that no player is ever emailed from dev.

## 6. Remote project status
Not created. When I last listed the connected Supabase account's organizations, only the existing paid organization
appeared; no Usual Dinks organization existed. Before any run I will confirm the new org's ID and free plan, and the project ref, through the Supabase connection.

## 7. CI status
PR #2: green (`database-and-api`, `secret-scan`). PR #3: the latest run is shown on the PR. The CI job now
includes `preflight_refusals`, `readdy_prompts` and `remote_rehearsal_{preseed,postseed}`.

## 8. Credential requirements
| Name | Where | Secret? | Used by |
|---|---|---|---|
| `SUPABASE_DEV_DB_URL` | GitHub `development` environment secret (repository secret if the repo goes private) | **Yes** | `deploy-dev`, `seed-dev`, `verify-dev` |
| `SUPABASE_DEV_PROJECT_REF` | environment or repository variable | No | the same |
| `SUPABASE_DEV_PUBLISHABLE_KEY` | environment or repository variable | No (browser-safe) | live API tests |
| Readdy preview env: `VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY` | Readdy settings | No | frontend |
No Supabase access token. No service-role key anywhere. Nothing is pasted into chat.

## 9. Adapter status
Ready: `contract/frontend` (data layer, auth, guards, actions, queries, hooks) is type-checked and unit-tested, and
packaged as prompts P1–P5. It has not been applied to Readdy, and must wait until `seed-dev` passes.

## 10. Remaining blockers
1. The dev organization and project do not exist (owner).
2. GitHub environment, secret and variables (owner).
3. PR merges (owner approval).
4. The seed allow-list ref (one-line PR after the ref is known).
5. Repository visibility decision (owner).
6. The organizer-workspace assignment text was not found in this project. P5 is written to fit either way.

## 11. Owner actions, in order
Visibility decision → setup guide parts A and B → merge #1, #2, #3 (merge commits) → send me the ref (not the password)
→ merge the allow-list PR → run `deploy-dev` → run `seed-dev` → manual auth checks (02 §5) → send Readdy P1–P5, checking each.

## 12. Recommended BD-TUD-004 scope
1. Execute and record the remote deployment, seed and live results (finish BD-TUD-003's pending columns).
2. Readdy integration review: verify each prompt's result in the preview, then a frontend snapshot and a build scan.
3. Transactional email through Resend: custom SMTP for the dev project, invitation emails, a verified sender domain (DNS on owner approval).
4. Cloudflare Turnstile on sign-up and password reset.
5. Organizer workspace completion and an end-to-end browser test suite (Playwright) against dev.
6. Production planning: separate project, `production` marker, backups, launch checklist. No production created without approval.
