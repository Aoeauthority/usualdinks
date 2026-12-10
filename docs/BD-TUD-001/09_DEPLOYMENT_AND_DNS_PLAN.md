# 09 · Deployment and Domain Plan

**Nothing in this plan has been executed.** No DNS changes, no purchases, no publishing. Each step marked 🔐 needs Shawn's explicit approval.

## 1. Domain verification (do first)

The code and the brief disagree:

| Source | Domain |
|---|---|
| Build Day brief BD-TUD-001 | `UsualDinks.com` |
| 001A code: `index.html` canonical + `og:url`, `src/config/club.ts` `CLUB.domain` | `theusualdinks.com` |

I could not resolve or load either domain from this environment.

**Shawn:** in Hostinger hPanel → Domains, confirm which domain(s) you own and send a screenshot of the DNS zone for the one to use. Then:
- If only `usualdinks.com` is owned: a one-line config change (`CLUB.domain`, canonical, og:url), made by Claude Code in Phase 1.
- If both: pick a primary and 301-redirect the other.
- If only `theusualdinks.com`: correct the brief and keep the code.

Until then, this plan writes **`<DOMAIN>`**.

## 2. DNS records (planned, not applied) 🔐

Assuming the domain is registered at Hostinger and uses Hostinger nameservers:

| Record | Host | Value | Purpose |
|---|---|---|---|
| A | `@` | Hostinger hosting IP (shown in hPanel when the domain is attached) | Website |
| CNAME | `www` | `<DOMAIN>` | www → apex |
| TXT / MX / CNAME | `send` (subdomain) | Values shown by Resend when adding the domain (SPF, DKIM, bounce MX) | Auth + notification email |
| TXT | `_dmarc` | `v=DMARC1; p=none; rua=mailto:<shawn's address>` then tighten to `quarantine` | Email reputation |
| CAA (optional) | `@` | `0 issue "letsencrypt.org"` | Restrict certificate issuers |

Do **not** touch existing MX records if Shawn already receives mail at the domain. Export the zone before any change (that is the DNS rollback).

## 3. Hosting configuration (Hostinger)

1. Attach `<DOMAIN>` to the existing hosting plan (if not already).
2. SSL: enable the free Let's Encrypt certificate and force HTTPS.
3. Deployment, two options:
   - **A (recommended): GitHub Actions builds, then uploads `out/` over SFTP/rsync** to `public_html`. Secrets stay in GitHub. The build runs in CI, not on Hostinger.
   - B: Hostinger's Git deploy (web/cloud plans support GitHub deployment). Simpler, but it builds on the host and needs env values configured in hPanel.
4. `.htaccess` in `public_html` (committed as `public/.htaccess` so Vite copies it):
   - HTTPS + canonical-host redirect
   - SPA fallback: if the file doesn't exist, serve `/index.html`
   - `Cache-Control: no-cache` for `index.html`. `max-age=31536000, immutable` for `/assets/*`
   - Security headers: CSP (see `08` §4), `X-Content-Type-Options`, `Referrer-Policy`, `Permissions-Policy`, HSTS (after HTTPS is confirmed)

## 4. Environments

| | Development | Production |
|---|---|---|
| Supabase | `usual-dinks-dev` (Free org, $0) 🔐 create | `usual-dinks-prod` (existing Pro org, +$10/mo) 🔐 create |
| Frontend | Readdy preview / localhost:3000 | `https://<DOMAIN>` |
| Data | Seeded fictional data allowed | Real only. `demoMode` off |
| Auth Site URL | `http://localhost:3000` | `https://<DOMAIN>` |
| Redirect URLs | `http://localhost:3000/auth/callback`, Readdy preview URL | `https://<DOMAIN>/auth/callback`, `https://www.<DOMAIN>/auth/callback` |

## 5. Environment variables

| Variable | Dev | Prod | Where set |
|---|---|---|---|
| `BASE_PATH` | `/` (Readdy sets its own) | `/` | build env |
| `VITE_SUPABASE_URL` | dev URL | prod URL | `.env.development` (local, git-ignored) / GitHub Actions vars |
| `VITE_SUPABASE_PUBLISHABLE_KEY` | dev key | prod key | same |
| `VITE_DEMO_MODE` | `true` allowed | `false` | same |
| `SUPABASE_ACCESS_TOKEN`, `SUPABASE_DB_PASSWORD`, `SUPABASE_PROJECT_REF` | — | CI secrets | GitHub Actions secrets |
| `HOSTINGER_SFTP_HOST/USER/KEY` | — | CI secrets | GitHub Actions secrets |
| `RESEND_API_KEY`, `TURNSTILE_SECRET` | dev values | prod values | Supabase dashboard (SMTP / Auth / Edge secrets) |

## 6. Database migrations

1. Local: `supabase db reset` + pgTAP tests on every PR (CI).
2. Dev: `supabase db push` to `usual-dinks-dev` after merge to `main`.
3. Prod 🔐: manual workflow-dispatch job, only after the dev smoke test passes. Steps: take a fresh backup → `supabase db push` → Security Advisor check → smoke test.
4. Never edit schema in the dashboard or through Readdy chat. If it happens, capture it with `supabase db diff` into a migration.

## 7. Launch sequence (Phase 6) 🔐

1. Domain confirmed, DNS zone exported (backup).
2. Prod Supabase created and configured (`08` §3 checklist).
3. Migrations applied to prod. Shawn's account created. Shawn inserted into `platform_admins`. League created via `admin_create_league` (`America/New_York`).
4. Resend domain verified (DNS), SMTP set, test emails delivered (verify, reset, magic link).
5. Frontend built with prod env, `demoMode` off, `noindex` **kept** for the private pilot.
6. Deploy to Hostinger. SSL green. SPA deep links work.
7. **Smoke test** (below).
8. Private pilot with the real group (link shared directly, still `noindex`).
9. After the pilot is signed off: flip `noindex`, add `robots.txt`/`sitemap.xml`, announce. The site is never presented as a functioning league platform before this point.

### Smoke test checklist

- [ ] `/`, `/schedule`, `/players`, `/standings`, `/stats`, `/matches`, `/about` load directly by URL (deep links) on mobile and desktop
- [ ] Sign up → verification email arrives (not in spam) → callback signs in → onboarding → join league
- [ ] Magic link and password reset work
- [ ] Register for a session, cancel, waitlist promotion email
- [ ] Submit a score as a player → opponent confirms → standings update
- [ ] As anon: admin RPC returns 401/403. Another player's phone is not retrievable via the REST API
- [ ] No console errors. No secret strings in the JS bundle

## 8. Rollback

| Layer | Rollback |
|---|---|
| Frontend | Re-deploy the previous Git tag (CI keeps the last 5 build artefacts) |
| Database (schema, no data loss) | Run the matching `rollback/*_down.sql` newest-first, in a transaction, after a backup |
| Database (data damaged) | Restore the Supabase daily backup (Dashboard → Backups), or the weekly dump into a new project |
| DNS | Re-import the exported zone. TTL 300 during changes |
| Auth config | Settings are documented in `04` §1. Re-apply manually |
| Email | Switch Supabase SMTP back to the built-in provider temporarily (low limits) |
