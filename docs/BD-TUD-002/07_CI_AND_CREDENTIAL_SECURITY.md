# 07 · CI and Credential Security

BD-TUD-002 · December 10, 2026 · Claude Code

## 1. Workflows

| Workflow | Trigger | Credentials | What it does |
|---|---|---|---|
| `backend-ci.yml` | every pull request; push to `main` | **none** (read-only `GITHUB_TOKEN`) | Starts a throwaway local Supabase in the runner and runs `scripts/test-local.sh` (every category in 04, plus the security advisor with `--fail-on info`). Second job: Gitleaks over **full git history** + credential-value scan. Uploads logs. |
| `deploy-dev.yml` | **manual only** (`workflow_dispatch`), `main` only | `SUPABASE_DEV_DB_URL` in protected environment `development` | Verifies target, dry run, `supabase db push` (migrations only), migration history. Never seeds or resets. |
| `frontend-snapshot.yml` | hourly + manual, `main` only | `FRONTEND_READ_TOKEN` (optional; inert until set) | Backs up the Readdy frontend repo into this repo (see 12). |

Pinned tooling: Supabase CLI `3.6.0` via npm, Gitleaks `v8.24.0` image, contract test dependencies via `package-lock.json`. Actions used are GitHub's own `actions/checkout@v4`, `actions/setup-node@v4` and `actions/upload-artifact@v4`. Pinning these to commit SHAs (e.g. via Dependabot) is a recommended follow-up.

CI status on PR #2: **green** (run on commit b28d374: all 11 test categories and the Gitleaks full-history scan pass). The first run failed on two runner bugs (relative output path, quoted multi-word command), fixed in b28d374.

## 2. Minimum credential for dev deployment

| Option | Reach | Verdict |
|---|---|---|
| **Database connection string for `usual-dinks-dev` only** (`supabase db push --db-url`) | One database. No Management API access, no other project, no other organization | **Recommended.** Nothing else is needed to apply migrations. |
| Scoped personal access token (Supabase now supports tokens limited to selected projects and per-capability read/write) | Selected project(s) only, with chosen permissions; expiry up to 1 year | Acceptable alternative if a Management-API step is ever needed (e.g. `supabase link`, config push). Scope: project `usual-dinks-dev` only; Migrations read-write; Project settings read. Never "all organizations". |
| Legacy account-level PAT | **Every org and project Shawn belongs to, including AoEAuthority** | **Do not use.** |

Sources: Supabase docs, [Personal access tokens](https://supabase.com/docs/guides/platform/personal-access-tokens), [Scoped personal access tokens are now generally available](https://supabase.com/changelog/scoped-personal-access-tokens-ga).

The connection string grants full control of the dev database (postgres role). That is the job, and its blast radius is the one free dev project. Use the **Session pooler** string (IPv4; GitHub runners cannot reach the IPv6-only direct host).

## 3. Exact GitHub settings Shawn needs to make (no values in chat)

Repository `Aoeauthority/usualdinks` → **Settings**:

1. **Environments → New environment → `development`**
   - *Deployment protection rules:* tick **Required reviewers**, add **Aoeauthority**. Tick **Prevent self-review** only if a second reviewer exists (otherwise leave off so Shawn can approve his own run).
   - *Deployment branches and tags:* **Selected branches and tags** → add `main`.
   - *Environment secrets → Add secret:* name `SUPABASE_DEV_DB_URL`, value = the Session pooler connection string from the dev project (Supabase dashboard → **Connect** → Session pooler), with the database password filled in. Paste it **only** into this GitHub field.
   - *Environment variables → Add variable:* `SUPABASE_DEV_PROJECT_REF` = the dev project ref (not secret).
2. **Branches → Add branch ruleset for `main`:** require a pull request, require status checks `database-and-api` and `secret-scan`, block force pushes and deletions.
3. **Code security → Secret scanning** and **Push protection:** enable if offered for this private repo.
4. **Actions → General → Fork pull request workflows:** leave "Require approval for all external contributors". The environment secret is never available to pull-request workflows in any case.

## 4. Controls in place

- The secret exists **only** in the `development` environment, which requires Shawn's approval and only runs from `main`. `backend-ci.yml` uses `pull_request` (never `pull_request_target`), so code from a PR can never read it.
- The deploy job refuses unless: the typed ref equals `SUPABASE_DEV_PROJECT_REF`; the connection string contains that ref; and (once 0009 is applied) the database's `private.environment` marker says `development:<ref>`.
- Secrets are passed through `env:`, never echoed. GitHub masks them in logs.
- Every workflow sets `permissions: contents: read` (snapshot: `contents: write` only to store backup refs). `persist-credentials: false` on checkouts that don't push.
- Concurrency group prevents two deploys at once.

## 5. Rotation

- Rotate the dev **database password** (Supabase → Project Settings → Database → Reset database password) every 90 days, after any suspected exposure, and when someone with access leaves. Then update the `SUPABASE_DEV_DB_URL` environment secret.
- If a scoped PAT is ever used: set an expiry (≤ 90 days); delete and recreate to rotate (tokens can't be edited).
- `FRONTEND_READ_TOKEN`: fine-grained token, single repo, Contents read-only, 90-day expiry.

## 6. Secret scanning

| Layer | Tool | Where |
|---|---|---|
| Git history | Gitleaks (full history) | CI job `secret-scan` |
| Credential values (Supabase secret keys, non-anon JWTs, Postgres URLs with passwords, Resend/Stripe/Turnstile secrets, committed `.env` files) | `tests/secret-scan/scan_frontend.py` | CI (repo); frontend repo CI on source **and** `out/` once it exists |
| Browser runtime | `assertPublicKey()` refuses `sb_secret_…` and any JWT whose role isn't `anon` | `contract/frontend/src/lib/supabase.ts` |

The local Supabase demo keys printed by `supabase status` are never written to files in this repo; the test scripts read them from the environment at run time.
