# 07 · Rollback and Recovery

BD-TUD-003 · December 10, 2026 · Claude Code

## 1. Source control (unchanged strategy, re-verified)

| Rule | Status |
|---|---|
| Two repositories with one writer each: `usualdinks` (Claude Code: backend, contract, docs) and the Readdy-created frontend repository (Readdy: pages and UI) | Unchanged. Readdy's frontend repo is not created yet |
| Readdy's GitHub Push (it replaces the whole `main` branch) is **never** connected to `usualdinks` | Stated in every Readdy prompt (doc 06) and in the BD-TUD-002 instructions |
| Frontend snapshots go into `usualdinks` under `refs/frontend-snapshots/<UTC>-<sha>` plus `latest` before changes can be lost | `frontend-snapshot.yml`, inert until `FRONTEND_REPO` and `FRONTEND_READ_TOKEN` exist. `source_control_backup` 8/8 locally |
| Contract code reaches Readdy only as generated prompts, never as a push into its repo | `scripts/build-readdy-prompts.py --check` in CI |
| Recommended for `main` once PRs are merged: branch protection requiring PRs and the `backend-ci` checks | Owner action (`Settings → Branches`), free for public repos and on paid plans for private ones |

## 2. Recording what is deployed

Every `deploy-dev` run writes to its **job summary**: the project ref, the deployed commit SHA (always `main`),
the applied migration versions, who ran it and when. The run's logs are kept as the `deploy-dev-results`
artifact for 30 days. The first remote deployment will be recorded in doc 01:

| Field | Value |
|---|---|
| Deployed commit | _pending_ |
| Migration versions | expected `20261210000100`–`0700`, `20261210000900` |
| Run URL | _pending_ |

## 3. Migration recovery

**Policy:** once a migration is applied to `usual-dinks-dev` it is never edited. Fixes are new forward migrations
(0010, …) that go through the same PR → CI → `deploy-dev` path.

| Situation | What happens | Recovery |
|---|---|---|
| A migration fails during `deploy-dev` | `supabase db push` applies each migration file in its own transaction. The failing file is rolled back and recorded as not applied, and the job stops before the marker and verification steps. Verified locally on this branch: a deliberately failing probe migration left no table and no history row | Fix in a **new** commit (the failing migration was never applied, so it may be corrected). Re-run `deploy-dev`. The dry run shows what remains |
| 0009 must be undone on dev | `supabase/rollback/20261210000900_down.sql` restores the exact pre-0009 catalog. The local `rollback` test proves it with a catalog snapshot identical before and after, and a clean re-apply (4/4) | Owner-approved manual step only: `psql "$SUPABASE_DEV_DB_URL" -f supabase/rollback/20261210000900_down.sql`, then `supabase migration repair --status reverted 20261210000900 --remote="$SUPABASE_DEV_DB_URL"`. There is no workflow for this on purpose |
| History and schema disagree | The preflight refuses (history must be a prefix of the repo), and the schema fingerprint shows the exact difference | Investigate. Never run `db reset` against a remote |
| Bad seed or test data | Seeding is a single transaction, so a refusal writes nothing. Data cannot be deleted afterwards because the audit log is append-only | Recreate the dev project (§4) |
| Dev project paused (free-plan inactivity) | Workflows fail at "connected" with a clear message | Restore it in the dashboard |
| Dev credential leaked | — | **Database → Settings → Reset database password**, update `SUPABASE_DEV_DB_URL` in GitHub. The credential reaches only this one fictional-data project |

## 4. Full recovery of the dev environment (disposable by design)

`usual-dinks-dev` holds only fictional data, so the simplest reliable recovery from any bad state is a rebuild.
It takes about 10 minutes and costs nothing:
1. Shawn deletes the project in the dashboard (**Project Settings → General → Delete project**). This is irreversible, and the person must confirm it in Supabase.
2. Shawn creates a new `usual-dinks-dev` (OWNER_SETUP_GUIDE A2–A6) and updates the two GitHub values.
3. I update the seed allow-list ref (one-line PR).
4. Run `deploy-dev` → `seed-dev`.

Automated remote resets are deliberately not provided: no workflow can delete data, and `supabase db reset` is never pointed at a remote.

## 5. Production (not in scope)

Nothing here creates or touches production. When production is approved later, it gets its own organization
or project, its own `production` environment marker (permanent, and refused by every seed and test path), its
own protected GitHub environment, and backups or PITR decided at that time.
