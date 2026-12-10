# 01 · Remote Deployment Report

BD-TUD-003 · December 10, 2026 · Claude Code

**Status: deployment tooling is ready and rehearsed. Nothing has been deployed.** Remote deployment is
waiting on Shawn: the free organization, the `usual-dinks-dev` project, the GitHub settings, the PR
merges and an explicit go-ahead. See `OWNER_SETUP_GUIDE.md`. This report is updated after the run.

| Item | Value |
|---|---|
| Target project | `usual-dinks-dev` in a new free organization `Usual Dinks`, not created yet |
| Project ref | _pending_ |
| Region | East US (North Virginia) `us-east-1` recommended (fallback `us-east-2`) |
| Deployed commit | _pending_ (recorded automatically in the `deploy-dev` job summary) |
| Migrations to apply | 0001, 0002, 0003, 0004, 0005, 0006, 0007, 0009, in that order |
| Excluded | `supabase/deferred/20261210000800_ratings_phase5.sql` (ratings stay deferred) |

## 1. Repository review (PR #1, PR #2, PR #3)

| Check | Result | Evidence |
|---|---|---|
| Branch dependencies | Linear stack: `main` ← PR #1 `bd-tud-001/architecture-and-migrations` ← PR #2 `bd-tud-002/dev-backend-foundation` ← PR #3 `bd-tud-003/remote-dev-integration` | `main` holds only the initial README commit, so there are no conflicts. GitHub reports PR #1 and #2 `mergeable: clean`. |
| Merge sequence | #1 → #2 → #3, each with **Create a merge commit** (not squash) | Squashing #1 would replay its changes in #2/#3 as duplicates. |
| Migration ordering | 0001–0007 come from PR #1. PR #2 adds 0009. 0008 sits in `supabase/deferred/`, outside the CLI's migration directory | `tests/remote/schema_verification.sql` V1 asserts exactly these 8 versions remotely. |
| CI | PR #2 head `9f2f3ed`: `database-and-api` ✅ and `secret-scan` ✅. PR #1 adds no workflow of its own; its migrations and tests run inside PR #2's CI. PR #3: see the PR checks | GitHub check runs |
| Secret scanning | gitleaks v8.24.0 over full history, plus the value-based scanner. The scanner's coverage grew in this BD to `.sh/.sql/.py/.toml` files and `scripts/`, `.github/` | `backend-ci.yml` `secret-scan` job |
| Deployment triggers | `deploy-dev`, `seed-dev` and `verify-dev` run **only** on `workflow_dispatch`, and only when the ref is `main` and the actor is the repository owner. `backend-ci` runs on PRs and pushes to `main` against a throwaway local stack with **no secrets** | workflow files |
| Unintended remote deployment on merge | **None possible.** No workflow that holds a remote credential has a `push` or `pull_request` trigger | as above |
| Destructive resets | None. No workflow calls `db reset`, `--linked` or `--include-seed`, and no script does `drop`/`truncate` remotely. `db reset` appears only in local test scripts against `127.0.0.1` | `grep -rn "db reset" .github scripts` |
| Production credentials | None exist, and none are referenced. The only remote credential is `SUPABASE_DEV_DB_URL` for one development project | workflow files |
| Frontend snapshot workflow | `frontend-snapshot.yml` (hourly) stays inert until `FRONTEND_REPO` and `FRONTEND_READ_TOKEN` exist. It can only push `refs/frontend-snapshots/*` | BD-TUD-002 doc 12 |

**Finding: the repository is public.** The BD-TUD-001 request was for a private repository. This is
not an exposure of secrets, since history scans clean, but it publishes the schema, docs and plans.
Shawn has a decision card. On GitHub Free, private repositories cannot use environment secrets or
required reviewers. In that case the credential becomes a repository secret, and the workflows' own guards
(main only, owner only, typed ref, authorization box, fail-closed preflight) still apply.

**Owner approvals needed:** repository visibility; marking PRs #1–#3 ready and merging them; the
environment's required reviewer (public repo); authorization to run `deploy-dev` and `seed-dev`.

## 2. Connection: session pooler, not direct

The deploy workflow requires the **Supabase session pooler** connection string
(`postgres.<ref>@aws-N-<region>.pooler.supabase.com:5432`):
- GitHub-hosted runners are IPv4-only. Supabase's direct connection (`db.<ref>.supabase.co`) is IPv6-only
  unless the paid IPv4 add-on is bought.
- The session pooler is IPv4, free, and keeps a real session, which migrations need. The transaction pooler (port 6543) does not.
- The pooler user name embeds the project ref (`postgres.<ref>`). That lets the preflight prove the string belongs to the expected project before connecting.

Sources: [Supabase IPv4/IPv6 compatibility](https://supabase.com/docs/guides/troubleshooting/supabase--your-network-ipv4-and-ipv6-compatibility-cHe3BP), [Connection strings](https://supabase.com/docs/reference/postgres/connection-strings).

## 3. Pre-deployment verification (fail closed)

`scripts/dev-preflight.sh` runs first in every remote workflow. Any failure stops the job before a single change.

| # | Brief requirement | Check |
|---|---|---|
| 1 | Deployment explicitly authorized | The `authorize` box must be ticked for this run. On a public repo the `development` environment also requires Shawn's approval |
| 2 | Project ref matches the approved configuration | The ref Shawn types must equal `SUPABASE_DEV_PROJECT_REF` (20 lowercase alphanumerics) |
| 3 | Target is the dedicated project | The connection string user must be exactly `postgres.<that ref>`, the host must be `*.pooler.supabase.com`, the port 5432, the database `postgres`, and the password set (no `[YOUR-PASSWORD]` placeholder) |
| 4 | Not part of AoEAuthority / no unrelated data | The `public` schema may contain **only** The Usual Dinks tables and views. A fresh project has none. Any other object means a wrong project, so stop. Claude also confirms through the Supabase connection, before Shawn runs anything, that the ref belongs to the new free org and not the paid org |
| 5 | No real customer data | `auth.users` may contain only `@example.test` accounts (a fresh project has none) |
| 6 | Environment is development | `private.environment` is either absent (first deployment) or exactly `development:<ref>`. A `production` marker is permanent and always refused. Seed and verify require the marker |
| 7 | Migration history consistent | The remote history must be empty or a prefix of the repository's migration list |
| 8 | No paid infrastructure | Nothing in the workflows can create or resize infrastructure: the only credential is a database login for one project. The free plan is confirmed through the Supabase connection (organization plan) before the run |

The refusal cases are covered by `tests/remote/preflight_test.sh`: 9 cases (wrong or missing ref, no
authorization, other project's string, direct-connection string, transaction-pooler port, foreign host,
placeholder password, missing secret). They run in CI. The database checks (4–7) were exercised against the
local stack, including a refusal when a foreign table exists.

## 4. Deployment procedure (`deploy-dev`)

1. Preflight (above).
2. `supabase db push --remote=<db url> --dry-run` prints the migrations it would apply.
3. `supabase db push --remote=<db url> --yes` applies them in filename order inside the CLI's migration
   transaction handling. No seed: `config.jsonc` has `db.seed.enabled: false` and `--include-seed` is never passed.
4. Registers `private.environment = ('development', <ref>)`, only if it is absent, and re-reads it.
5. Writes the deployment record (commit SHA, migration versions, actor, time) to the job summary.
6. `scripts/remote-verify.sh pre-seed` runs the schema verification, fingerprint, SQL suites and security advisor (see doc 03).

**Rehearsal:** the same `db push --remote=<url>` path was run locally: a database at 0007 received 0009,
and `migration list` matched local and remote versions. CI's `remote_rehearsal_*` categories run the whole
verification sequence against a fresh local stack on every PR.

## 5. Post-deployment verification (what will be recorded here)

| Area | Check (file) | Remote result |
|---|---|---|
| Tables | V3: exactly the 24 application tables in `public` | _pending_ |
| Constraints, indexes, policies, grants, functions, views, triggers, enums | Schema fingerprint: 689 catalog lines must equal `tests/remote/expected_schema.txt` (the CI-tested migrations) | _pending_ |
| RLS | V4 on every public table; V4b private tables grant nothing to API roles | _pending_ |
| RPC permissions | V7 anon executes nothing; V8 every SECURITY DEFINER function pins `search_path`; V9 no SQL-execution helper | _pending_ |
| Views | V10 five statistics views, `security_invoker=true` | _pending_ |
| Verified email | V11 39 restrictive policies; V12 helpers present | _pending_ |
| Cross-league isolation | V13 same-league triggers on five linking tables | _pending_ |
| Environment protection | V14 marker `development:<ref>`; V15 guard trigger | _pending_ |
| Least privilege | V5/V6 table privileges; V16 audit log append-only | _pending_ |
| Exposure | V19 no `pg_graphql`; V20 nothing in the Realtime publication | _pending_ |
| Advisors | `supabase db advisors --remote` security (fail on any finding) and performance (fail on error), plus the dashboard advisors via the Supabase connection | _pending_ |

Expected differences on the hosted platform, to be judged when they appear: platform-managed extensions
(excluded from the fingerprint); a dashboard-only "leaked password protection" advisor item, which is a Pro-plan
feature and will be documented, not bought; and whether the hosted `postgres` role is allowed to drop
`pg_graphql`. If it is not, V19 fails and Shawn switches the extension off under **Database → Extensions**.
