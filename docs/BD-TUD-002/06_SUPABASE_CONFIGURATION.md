# 06 · Supabase Configuration

BD-TUD-002 · December 10, 2026 · Claude Code

## 1. Status

| Item | Status |
|---|---|
| Local stack (`supabase/config.jsonc`) | **Configured and tested** |
| Organization `Usual Dinks` (Free) | **Does not exist yet.** Checked through my Supabase connection on Dec 10: the only organization visible is the existing paid org that also holds AoEAuthority. |
| Project `usual-dinks-dev` (US East, Free) | **Not created.** Nothing remote was touched. |

## 2. Local auth configuration (applied and tested)

| Setting | Value | Verified by |
|---|---|---|
| Email + password sign-in | enabled | API test setup |
| Email confirmation required | `enable_confirmations = true` | A7 (unconfirmed sign-in refused) |
| Password minimum / complexity | 10 chars, lower + upper + digits | config |
| Secure password change | `secure_password_change = true` | config |
| Secure email change | `double_confirm_changes = true` (old and new address must confirm) | config |
| Magic link | enabled (email OTP) | A9a; seed accounts sign in by magic link |
| Password reset | enabled | A9c |
| Auth email frequency | one per address per 60 s | config |
| Anonymous sign-ins | **disabled** | A8 |
| Phone / SMS sign-in | **disabled** | config |
| Social providers (Google etc.) | **disabled** (deferred) | config |
| Manual identity linking | disabled | config |
| Refresh-token rotation | enabled; JWT expiry 3600 s | config |
| Site URL | `http://localhost:3000`: the **verified** dev port (`vite.config.ts` → `server.port: 3000`) | config |
| Redirect allow-list | exactly `http://localhost:3000/auth/callback`, `http://127.0.0.1:3000/auth/callback` | A9b: a magic link requested with `redirect_to=https://evil.example.com` used the site URL instead |
| Exposed API schemas | `public` only (no `graphql_public`, never `private`) | B1–B4 |
| `auto_expose_new_tables` | false | config |
| Automatic seeding | **off** (`db.seed.enabled = false`); the seed runs only via `scripts/seed-dev.sh` | 08 |

The Readdy preview origin is **not known** (it is not in the exported source). Add it to the allow-list once Shawn shares the preview URL. **No production-domain callbacks** are configured, because the domain is still unconfirmed (`theusualdinks.com` in code vs `usualdinks.com` in the brief).

## 3. Settings to apply in the dev dashboard (they do not travel with migrations)

On hosted Supabase, auth settings live in the dashboard, not in `config.jsonc`. After the project exists:

1. **Authentication → Sign In / Providers → Email:** Enable; Confirm email ON; Secure email change ON; Secure password change ON; minimum password length 10, lowercase + uppercase + digits.
2. **Authentication → Sign In / Providers:** Anonymous sign-ins OFF; Phone OFF; every social provider OFF.
3. **Authentication → URL Configuration:** Site URL `http://localhost:3000`; Redirect URLs: `http://localhost:3000/auth/callback`, `http://127.0.0.1:3000/auth/callback`, plus the Readdy preview `…/auth/callback` once known. Nothing else.
4. **Authentication → Rate Limits:** keep defaults or lower. Note: the built-in mailer on the free tier is limited to a few emails per hour and only to team members' addresses; **no real notification emails** are sent in BD-TUD-002.
5. **Database → Extensions:** confirm `pg_graphql` is **disabled** after migration 0009 (if the migration warned that it could not drop it, disable it here).
6. **Project Settings → Data API:** exposed schemas = `public` only.
7. **Realtime:** no tables are in the `supabase_realtime` publication (B7). Leave it that way.

Manual tests that need Shawn (a real inbox): sign up and confirm; magic link; password reset; email change on both addresses. Use addresses he controls, never member addresses.

## 4. Remote procedure (only after Shawn approves and confirms the target)

1. Shawn creates org **Usual Dinks** (Free) and project **usual-dinks-dev** (US East, Free), and sends me the **org slug and project ref** (not secrets).
2. I verify through the Supabase connection: org name and **plan = free**; project name, ref, region; **0 auth users; no tables in `public`**. I never pick a project by a similar name.
3. Shawn stores the database connection string as an environment secret (see 07). I never see it.
4. A PR adds the ref to the seed allow-list (`supabase/seed/00_guard.sql`) and sets the environment variable `SUPABASE_DEV_PROJECT_REF`.
5. Shawn runs **deploy-dev** (manual, protected, approval required). It verifies the target, prints a dry run, then applies migrations (no seed, no reset) and lists migration history.
6. One-time marker: `insert into private.environment (name, project_ref) values ('development', '<ref>')` in the SQL editor.
7. Seed: `scripts/seed-dev.sh development <ref>` with the connection string from the protected environment.
8. Run the Security and Performance Advisors (dashboard) and the API test against dev, and record results.

No destructive reset is ever run remotely.
