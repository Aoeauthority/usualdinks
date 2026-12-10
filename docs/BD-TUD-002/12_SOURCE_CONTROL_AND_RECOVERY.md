# 12 · Source Control and Recovery

BD-TUD-002 · December 10, 2026 · Claude Code

## 1. Repositories (unchanged decision: two repos, one writer each)

| Repo | Writer | Status |
|---|---|---|
| `Aoeauthority/usualdinks` (backend, docs, tests, CI, adapter source) | Claude Code via PRs; Shawn approves and merges | Exists. PR #1 (BD-TUD-001) draft, **not merged**. PR #2 (BD-TUD-002) draft. |
| Frontend repo (created by Readdy's GitHub integration) | Readdy Push | **Does not exist yet** (needs Readdy Pro or higher; no upgrade bought). |

## 2. Backups live outside the repo Readdy pushes to

BD-TUD-001 proposed a snapshot workflow **inside** the frontend repo. BD-TUD-002 tested that assumption and dropped it: a Readdy Push replaces the whole `main`, including `.github/`, so a workflow stored there does not survive (test SC5).

New design: `usualdinks` pulls a copy of the frontend's `main` and stores each distinct commit as an immutable ref `refs/frontend-snapshots/<UTC time>-<sha>` (plus `latest`). Readdy never pushes to `usualdinks`, so these refs cannot be overwritten by Readdy.

- Script: `scripts/snapshot-frontend.sh`
- Workflow: `.github/workflows/frontend-snapshot.yml` (hourly + manual). **Inert** until Shawn sets variable `FRONTEND_REPO` and secret `FRONTEND_READ_TOKEN` (fine-grained token: the frontend repo only, Contents read-only).
- Timestamped refs are never force-pushed; only `latest` moves. A rewritten frontend `main` is detected and reported.

## 3. Verified, not assumed (`tests/source-control/snapshot_test.sh`): 8/8 PASS

| ID | Check |
|---|---|
| SC1 | First snapshot taken |
| SC2 | A Readdy-style overwrite (unrelated history force-pushed to `main`) is detected |
| SC3 | The previous version is still in the backup after the overwrite |
| SC4 | The overwrite really removed it from the frontend repo |
| SC5 | A snapshot workflow stored in the frontend repo did **not** survive the overwrite |
| SC6 | The restored branch is byte-identical (same tree hash) to the original |
| SC7 | The full prior history (both commits) is restored |
| SC8 | No duplicate snapshot when nothing changed |

Hourly snapshots mean up to one hour of Readdy edits could be lost between snapshots; Readdy's own version history covers that window. Shawn can also run the workflow manually right before any Push.

## 4. Recovery procedure (after an unwanted Readdy Push)

1. In `usualdinks`: Actions → **frontend-snapshot** → Run workflow (captures the current state too).
2. Find the good snapshot: `git fetch origin 'refs/frontend-snapshots/*:refs/frontend-snapshots/*' && git for-each-ref refs/frontend-snapshots`.
3. Push it to the frontend repo as a branch: `git push <frontend-url> refs/frontend-snapshots/<name>:refs/heads/recovery/<date>`.
4. In Readdy, **Pull** that state (or re-apply from it), then Push. Re-apply the integration files from `contract/frontend/` if they were lost.

## 5. Until the frontend repo exists

The frontend lives in Readdy. Claude Code works from Readdy zip exports (read-only). The integration files are kept canonically in `usualdinks/contract/frontend/`, and a reference snapshot of the four 001A files they depend on is in `tests/frontend-contract/fixtures-001a/` (refresh it when Readdy changes them).
