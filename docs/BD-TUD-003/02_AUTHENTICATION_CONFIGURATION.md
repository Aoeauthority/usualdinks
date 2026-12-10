# 02 · Authentication Configuration (development)

BD-TUD-003 · December 10, 2026 · Claude Code

**Status:** the specification is final and verified on the local stack (`supabase/config.jsonc` mirrors it).
The hosted settings are applied by Shawn in the dashboard (`OWNER_SETUP_GUIDE.md` A6) and then checked
automatically by `tests/remote/exposure_checks.mjs` in `seed-dev` and `verify-dev`. Settings are entered
by hand rather than pushed with `supabase config push` because that needs a Supabase access token, and BD-TUD-002
chose not to hold one (07_CI_AND_CREDENTIAL_SECURITY).

## 1. Settings

| Setting | Dev value | Why | Verified by |
|---|---|---|---|
| Email provider | On | MVP is email + password | X1 |
| Confirm email | **On** | The database also refuses writes from unverified accounts (0009) | X3, A7 |
| Secure email change | On | A change needs confirmation from both the old and the new address | manual (§5) |
| Secure password change | On | Recent sign-in required to change a password | manual (§5) |
| Allow new users to sign up | On | Players create accounts. Club membership is still invitation-only in the database (`self_join_enabled=false`, `join_league` refuses invite-only leagues) | API D-matrix |
| Anonymous sign-ins | **Off** | No anonymous accounts | X2, A8 |
| Phone, OAuth (Google, Apple…), SAML | **Off** | Google is deferred by decision; nothing else is needed | X1, X4 |
| Minimum password length | 10 | | X5a |
| Password character requirements | lower + upper + digits | | X5b, X5c |
| Site URL | `http://localhost:3000` | Dev frontend port (verified in the 001A Vite config) | manual |
| Redirect URLs | `http://localhost:3000/auth/callback`, `http://127.0.0.1:3000/auth/callback` (+ the Readdy preview's `/auth/callback` when known) | Every auth email returns to one route. Anything else falls back to the Site URL | manual (§5) |
| JWT expiry | 3600 s (default) | | X6a |
| Refresh-token rotation | On (default) | A used refresh token is replaced | X6b |
| Sign-out | `scope=global` revokes every refresh token | | X6c |
| Email sending | Built-in service, unchanged | It delivers **only to members of the Supabase organization** (Shawn), at about 2 emails/hour. No real player can receive anything from dev. Custom SMTP (Resend) is a later phase | Supabase docs |
| Rate limits | Defaults | | — |

Source for the email restriction: [Supabase Auth SMTP](https://supabase.com/docs/guides/auth/auth-smtp):
"Supabase Auth will refuse to deliver messages to addresses that are not part of the project's team."

## 2. Account flows (implemented in `contract/frontend/src/auth/AuthProvider.tsx`)

| Flow | Call | Result |
|---|---|---|
| Register | `auth.signUp(email, password, { emailRedirectTo: <origin>/auth/callback })` | No session until the email is confirmed. The page shows "check your email" |
| Verify email | Link → `/auth/callback?code=…` → supabase-js PKCE exchange → `signed_in` | `get_my_profile().email_verified = true`, and writes are allowed |
| Sign in | `signInWithPassword` | `email_not_confirmed` is shown as "confirm your email first" |
| Password reset | `resetPasswordForEmail(email, { redirectTo: /auth/callback?next=/settings })` → `PASSWORD_RECOVERY` event → "Choose a new password" → `updateUser({ password })` | The response is the same whether or not the account exists |
| Email change | `updateUser({ email })` | Links go to both addresses (secure change) |
| Sign out | `signOut()` / `signOut({ scope: 'global' })` | |
| Session | `persistSession`, `autoRefreshToken`, `flowType: 'pkce'` | |
| Post-sign-in redirect | `safeNextPath(?next)` | Same-site paths only. Unit test F20 blocks `https://…`, `//…`, backslashes and `javascript:` |

Onboarding order for a real player: register → confirm email → create a player profile (`/profile`) →
open the organizer's invitation link (`/join?token=…`) → `accept_invitation` (email-bound, single use,
expiring) → member.

## 3. Development-only test identities

| Identity | Email | Created by | Notes |
|---|---|---|---|
| Platform admin, organizer, scorekeeper, Player Alpha, other-club organizer, other-club player | `*@example.test` (6) | guarded seed | Random never-recorded passwords. `example.test` is a reserved, undeliverable domain |
| Per-run API test identities (13 per run) | `<role>-<run>@example.test` | `tests/lib/test-users.mjs` over the dev DB connection | Random passwords held in memory for one run. Never a service-role key |
| Shawn's own address | real | Shawn, by signing up | The only identity that can receive dev emails. Use it for the manual checks in §5 |

Real player accounts are never allowed in dev. The checks enforce that like this:
- **Seeding** (`seed-dev`, and the SQL seed guard) requires that every account is `@example.test`.
- **Deploy and verify** allow, besides the `@example.test` fixtures, at most **5** other accounts. Those are
  for Shawn's own manual email checks (§5). More than that means the target is not the disposable dev
  database, and the preflight refuses (V21 checks the same thing after deployment).

So run `seed-dev` **before** signing up with your own address. Re-seeding after that means recreating
the dev project (doc 07).

## 4. What the automated checks cannot see

The redirect allow-list, the email templates and the secure-email-change double confirmation are only
observable in an email. Sending email to test addresses is impossible on the built-in service by design, so these
are manual checks (§5). Supabase's `/auth/v1/settings` endpoint does not report the password policy, so it is
checked behaviourally: weak sign-ups are rejected with `422 weak_password` before any email is attempted.

## 5. Manual checks for Shawn (about 10 minutes, after `seed-dev`)

Use your own email address. Mind the limit of about 2 emails per hour.
1. In the dev frontend (`npm run dev` with the dev env values), create an account and confirm it from the email.
   The link must open `http://localhost:3000/auth/callback…` and sign you in.
2. Sign out, choose **Forgot password**, and set a new password from the link.
3. Edit a redirect: in the address bar, change the `redirect_to` in a fresh reset link to `https://example.com`.
   You must land on `http://localhost:3000` (Site URL), not example.com.
4. **Settings → Change email** to a second address you own. Both addresses must receive a confirmation.
Report pass or fail in the thread and it is recorded in 03.
