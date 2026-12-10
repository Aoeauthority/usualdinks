# 04 · Authentication and Permissions

> **Status update (BD-TUD-002, Dec 10, 2026):** Some statements below are out of date. The `Aoeauthority/usualdinks` repo now exists (created by Shawn) and this work is in **draft PR #1, not merged**. The "29 checks" were 26 SQL assertions + 1 concurrency scenario + 1 secret-scan script + 1 parity comparison, run on plain PostgreSQL 16 (not Supabase). Leagues now default to members-only and invitation-only, and the placeholder-player session flag was replaced (migration 0009). See `docs/BD-TUD-002/01_ARCHITECTURE_RECONCILIATION.md` §3.

## 1. Account system (Supabase Auth)

| Capability | Recommendation | MVP? |
|---|---|---|
| Email + password | ✅ Primary method. Minimum 10 characters, leaked-password protection on (Supabase Pro feature) | Yes |
| Email verification | ✅ **Required** before a user can create a player profile or register for sessions | Yes |
| Password reset | ✅ Supabase reset flow, redirect to `/account/reset` | Yes |
| Magic link | ✅ Offered as "Email me a sign-in link". Good for casual, older or infrequent players | Yes |
| Google sign-in | ⏸ Optional. Justified only if players ask. Needs a Google Cloud OAuth client and consent screen (free) | Decision for Shawn |
| Bot protection | ✅ Cloudflare Turnstile on sign-up, sign-in, reset (free, native Supabase support) | Yes |
| MFA (TOTP) | ✅ Required for platform admins, optional for league admins | Phase 2 |
| Session management | Supabase JWT (1h) + refresh tokens. "Sign out everywhere" on the account page. Refresh-token reuse detection on | Yes |
| Account deletion | Self-service on `/account`. Calls the `delete-account` Edge Function (service role). Profile anonymised if it has match history | Phase 2 |

### Auth settings checklist (per Supabase project)

- Site URL: `https://usualdinks.com` (prod) and `http://localhost:5173` (dev)
- Redirect allow-list: `https://usualdinks.com/auth/callback`, `https://www.usualdinks.com/auth/callback`, dev localhost. **No wildcards in prod.**
- Confirm email: ON · Secure email change (both addresses): ON · Leaked password protection: ON
- Custom SMTP: Resend (`no-reply@send.usualdinks.com`)
- Auth rate limits: keep Supabase defaults or tighten them. Turnstile on
- Disable anonymous sign-ins. Disable phone auth (not needed)

## 2. Onboarding flow

1. Sign up (email+password or magic link) → verification email → `/auth/callback`.
2. First sign-in with no player profile → `/onboarding`: display name, slug (auto-suggested), optional avatar, city, self-rated skill, hand. Inserts into `players` (RLS forces `user_id = auth.uid()`).
3. Optional `/onboarding/contact`: phone, emergency contact → `player_private`.
4. Join league (`join_league` RPC) → dashboard.
5. **Claiming a placeholder** (admin pre-created the player): Phase 2 adds `claim_player(token)` using the same hashed-token pattern as admin invitations. Admins send a claim link instead of the player creating a duplicate.

Profile completion = display name + slug + league membership. The dashboard shows a checklist until it is complete.

## 3. Roles

| Role | How assigned | Stored in |
|---|---|---|
| Public visitor | Not signed in (`anon`) | — |
| Registered player | Signed in, verified, has a `players` row, active `league_members` row | `players`, `league_members` |
| Scorekeeper | Invited by league owner | `league_admins.role = 'scorekeeper'` |
| League admin | Invited by league owner | `league_admins.role = 'admin'` |
| League owner | Creator of the league | `league_admins.role = 'owner'` |
| Platform admin | Inserted manually by Shawn via SQL editor | `platform_admins` |

Roles are **never** read from user-editable JWT metadata. Every check queries the tables above through `private.*` helper functions.

### Administrator invitations

`create_admin_invitation(league, email, role)` (league owner only, 20/day). A random 32-byte token is returned **once** and emailed. Only its sha256 is stored. `accept_admin_invitation(token)` requires a signed-in user **whose verified email matches the invitation**. It expires after 7 days, is single-use and audited. Tested: wrong token rejected, right token with wrong account rejected.

## 4. Permission matrix

✅ allowed · 🔸 own data only · ❌ denied (enforced in the database, not just the UI)

| Action | Public | Player | Scorekeeper | League admin / owner | Platform admin |
|---|---|---|---|---|---|
| View schedule, sessions, rosters (public league) | ✅ | ✅ | ✅ | ✅ | ✅ |
| View player directory and public profiles | ✅ | ✅ | ✅ | ✅ | ✅ |
| View final results, standings, stats | ✅ | ✅ | ✅ | ✅ | ✅ |
| View another player's phone/emergency contact | ❌ | ❌ | ❌ | ✅ (own league's players) | ✅ |
| Edit a player profile | ❌ | 🔸 | 🔸 | ✅ (own league's players) | ✅ |
| Register / cancel for a session | ❌ | 🔸 | 🔸 | 🔸 + remove others | ✅ |
| Mark attendance | ❌ | ❌ | ✅ | ✅ | ✅ |
| Create sessions, seasons, venues | ❌ | ❌ | ❌ | ✅ | ✅ |
| Create matches | ❌ | ❌ | ✅ | ✅ | ✅ |
| Submit a score | ❌ | 🔸 (own matches) | ✅ (as admin entry) | ✅ | ✅ |
| Confirm / dispute a score | ❌ | 🔸 (opponent side only) | — | — | — |
| Correct a final score / resolve dispute | ❌ | ❌ | ✅ (reason required) | ✅ | ✅ |
| Void a match | ❌ | ❌ | ❌ | ✅ | ✅ |
| Invite admins | ❌ | ❌ | ❌ | Owner only | ✅ |
| Create a league | ❌ | ❌ | ❌ | ❌ | ✅ |
| Read audit log | ❌ | ❌ | ❌ | ✅ (own league) | ✅ |
| Grant platform admin | ❌ | ❌ | ❌ | ❌ | SQL editor only |

## 5. Least-privilege mechanics

- `anon` has **SELECT only**, on specific columns of public tables, filtered by RLS. It has **zero** function EXECUTE rights in `public` (test T1c).
- `authenticated` has column-scoped INSERT/UPDATE only where a player edits their own data. Everything else goes through RPCs.
- RPCs are `SECURITY DEFINER`, `search_path=''`, and check identity and role on their first line.
- The `service_role` key exists only in Edge Function secrets.
