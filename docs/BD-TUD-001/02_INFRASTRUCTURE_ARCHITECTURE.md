# 02 · Infrastructure Architecture

## 1. Recommendation (one primary architecture)

**Static React frontend on Hostinger, backed by a dedicated Supabase project. GitHub is the source of truth. No custom servers.**

```
 Browser (public visitors, players, admins)
    │  HTTPS (Hostinger free SSL)
    ▼
 Hostinger web hosting ── serves the static `out/` build of the Readdy React 19 + Vite app
    │  supabase-js with the PUBLISHABLE (anon) key only
    ▼
 Supabase project "usual-dinks-prod" (Pro org, Micro compute)
    ├─ Auth: email+password, verification, reset, magic link (Google optional)
    ├─ Postgres: RLS on every table, explicit grants, SECURITY DEFINER RPCs
    ├─ Edge Functions: email sender, account deletion, contact form
    └─ Daily backups (Pro)
    │
    ▼
 Resend (SMTP for auth email + notification email, from usualdinks.com)

 GitHub: frontend repo (Readdy-created; Readdy is the only writer) ── CI build → Hostinger
         Aoeauthority/usualdinks (Claude Code via PRs) ── migrations, functions, tests, contract, docs
```

### Why this combination

| Priority | How it is met |
|---|---|
| Low operating cost | Hostinger is already paid. Supabase adds **$10/mo** to an org that already pays the Pro base. Resend free tier covers a local league |
| Reliable auth | Supabase Auth: verified email, reset, magic links, MFA, session refresh, all managed |
| Secure DB access | Postgres RLS + explicit grants + server-side RPCs, tested (see `migrations/tests`) |
| Straightforward deploy | Static build. Hostinger supports GitHub deploy on web/cloud plans (verified, see `11`) |
| Minimal maintenance | No servers, no containers, no microservices. Business logic lives in versioned SQL |
| Future scalability | Supabase scales compute in place. Schema is multi-league from day one |
| Compatibility | Readdy React output is a standard SPA. Only data hooks change, not the design |
| Dev/prod separation | Separate Supabase projects and env files. Prod keys never in dev |

## 2. Options evaluated

| Option | Verdict | Reason |
|---|---|---|
| **A. Hostinger static + Supabase (recommended)** | ✅ | Cheapest, simplest, uses what is already paid for |
| B. Readdy hosting + Supabase | Fallback | Easiest publishing from Readdy, but needs a paid Readdy plan ($25/mo Starter verified) and ties production to Readdy |
| C. Readdy Backend (built-in DB) | ❌ | Not reviewable as migrations, no clear RLS/grant control, lock-in |
| D. Hostinger Node.js app + own API + MySQL | ❌ | More code, more to secure, own auth to build. No benefit at this scale |
| E. Vercel/Netlify + Supabase | Viable alt | Free tiers and preview deploys are excellent. Not needed while Hostinger is paid. Revisit if Hostinger deploys are painful |
| F. Reuse `pickleball-today` Supabase project | ❌ | Different product, shared blast radius, cron jobs and public tables unrelated to the league |

## 3. Component decisions

**Frontend framework (verified from the export).** React 19 + Vite 8 + TypeScript + Tailwind 3, a pure client-side SPA that builds to `out/`. Client routing needs an Apache fallback on Hostinger (`.htaccess` rewrite to `index.html`). See `09`. `@supabase/supabase-js` is already a dependency.

**Database.** Supabase Postgres 17, a **new dedicated project** per environment. All schema comes from reviewed migrations in Git, never from the dashboard or Readdy chat.

**Server logic.** Postgres `SECURITY DEFINER` functions (RPCs) for every multi-step or privileged write (registration, scoring, admin actions). Edge Functions only where something must happen outside the DB: sending email, deleting an auth user, the contact form with CAPTCHA.

**Authentication.** Supabase Auth (see `04`).

**Email.** Resend via Supabase custom SMTP. Supabase's built-in email is rate-limited and meant for testing only, so production needs custom SMTP. Sender domain `send.usualdinks.com` (SPF/DKIM records in Hostinger DNS).

**Bot protection (recommended).** Cloudflare Turnstile on sign-up, login, password reset and the contact form. Supabase Auth supports it natively. It is free.

**Realtime.** Not needed for MVP (see `07` §4).

## 4. Environments

| Env | Supabase | Frontend | Who uses it |
|---|---|---|---|
| Local | Supabase CLI (`supabase start`, Docker) | `npm run dev` | Claude Code, migration tests |
| Development | `usual-dinks-dev` in a **separate Free org** ($0, pauses after 7 idle days) | Readdy preview / local | Readdy design work, Shawn testing |
| Production | `usual-dinks-prod` in the existing **Pro org** (Micro, +$10/mo) | Hostinger `usualdinks.com` | Real players |

Rules:

- Migrations flow **local → dev → prod**, always through Git.
- Readdy is connected **only** to the dev project, if at all.
- Prod is never seeded with sample data. Dev may be.
- Separate `.env.development` and `.env.production`. Only `VITE_SUPABASE_URL` and the **publishable** key reach the browser.

## 5. Source control: two repos, one writer per file

### Verified constraints
- A Readdy **Push replaces the entire `main` branch** (Readdy docs + 001A handoff).
- Readdy's GitHub integration can **only create a new repo** with its own name. It cannot bind to a repo we create (Readdy docs). That is why `readdy-4c1bcc` and `readdy-bd327d` exist empty.
- Branch protection does **not** fix this. Protecting `main` against force-push would simply make Readdy's Push fail. Leave the frontend `main` unprotected for the Readdy app.

### Options evaluated

| Option | Verdict |
|---|---|
| One repo with frontend + `supabase/` | ❌ A Readdy Push made without a prior Pull silently deletes migrations and tests |
| One repo, Claude Code edits pages on branches | ❌ Two agents editing the same files. Conflicts are guaranteed |
| **Two repos + file-ownership rule + automatic snapshots** | ✅ Simplest setup that is actually reliable |

### Recommended workflow

| Repo | Owner (only writer) | Contents | Protection |
|---|---|---|---|
| **Frontend**: created by Readdy (auto-named, private) | **Readdy** writes `main` via Push. Claude Code reads only | The React app exactly as in Readdy | None on `main` (Readdy must push). Snapshot Action (below) |
| **`Aoeauthority/usualdinks`**: created by Shawn | **Claude Code** via PRs. Shawn approves | `supabase/migrations`, `supabase/functions`, `supabase/tests` (pgTAP), `seed/`, `contract/` (generated DB types + DTO adapter source), `docs/` (these deliverables), CI | `main` protected: PR + passing CI required |

**Source-of-truth policy**
- UI (pages, components, styles, copy, routes): **Readdy**.
- Database, auth config, RLS, RPCs, Edge Functions, tests, ops docs: **`usualdinks`**.
- The integration contract (`07`) and the generated `contract/` files: **`usualdinks`**. Readdy consumes them.

**How backend code reaches the frontend without two writers**
1. Claude Code writes the data adapter (`src/lib/supabase.ts`, `src/data/adapters/supabase.ts`, the async `repository.ts`/`useClubData.ts`) in `usualdinks/contract/frontend/`, tested against the dev DB.
2. Shawn gives Readdy one instruction per integration step: "replace these files with the attached versions; do not change anything else". Readdy applies them and Shawn Pushes. **Readdy remains the only writer of the frontend repo**, and Readdy's version history records every change.
3. Claude Code pulls the frontend repo read-only and runs lint, type-check, build and the N8 secret scan to confirm the integration.
4. Fallback when a change is too large to paste: Claude Code opens a PR on the frontend repo and merges it, and Shawn **immediately clicks Pull in Readdy before any further Readdy edit**. This is the only time Claude Code writes there, and it must be announced each time.

**Snapshots before every overwrite (safety net)**
A GitHub Action in the frontend repo runs on every push to `main` and creates `snapshot/<date>-<old-sha>` from `github.event.before`. Even an accidental overwrite is recoverable in one click, without relying on anyone remembering to Pull. Claude Code installs it in Phase 1. It is a one-time file in `.github/`, which Readdy has not been seen to touch. That is verified on the first Push.

**Per-task rule:** every Build Day task names which repo it changes. No task changes both.

## 6. Backup and recovery

| Layer | Mechanism | RPO / RTO (estimate) |
|---|---|---|
| Database (prod) | Supabase Pro daily backups (7-day retention per Supabase docs) | ≤24h data loss / ~1h restore |
| Database (extra) | Weekly `supabase db dump` (schema + data) into a private store, via a scheduled GitHub Action | ≤7 days, independent of Supabase |
| Schema | Migrations in Git | Full |
| Frontend | Git + Hostinger file backups (daily on Unlimited/Pro plans; not on Premium) | Redeploy in minutes |
| Auth users | Included in the DB backups (auth schema) | Same as DB |

PITR ($100/mo per 7 days, verified) is **not** recommended at this scale.

## 7. Environment variables and secrets

| Name | Where | Exposure |
|---|---|---|
| `VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY` | Frontend build env | Public by design (RLS protects data) |
| `SUPABASE_SERVICE_ROLE_KEY` / secret key | Supabase Edge Function secrets **only** | Never in frontend, repo, Readdy chat or Hostinger |
| `RESEND_API_KEY` | Supabase SMTP settings + Edge Function secrets | Server only |
| `TURNSTILE_SECRET` | Supabase Auth settings / Edge Function secrets | Server only |
| `SUPABASE_ACCESS_TOKEN`, `SUPABASE_DB_PASSWORD` | GitHub Actions secrets (for migrations) | CI only |

A pre-commit secret scan (gitleaks) and a CI check that fails if `service_role` or `sb_secret_` appears in `src/` are part of Phase 1.
