# 08 · Security Requirements

Every control below is either **implemented in the proposed migrations and tested** (✅ T-number refers to `migrations/tests`) or **assigned to a phase** (⏳).

## 1. Mandatory requirements → how they're met

| Requirement | Implementation | Status |
|---|---|---|
| RLS on private tables | RLS enabled on **every** public table. Audit/admin tables also `FORCE` RLS. Test asserts no table lacks it | ✅ T1a |
| Explicit database grants | Supabase's default `GRANT ALL` to anon/authenticated is revoked first (migration 0001). Each table then gets column-level grants | ✅ T1b, T1f |
| No publicly callable arbitrary SQL functions | Postgres's default `EXECUTE TO PUBLIC` is revoked. No dynamic SQL anywhere. anon can execute **zero** public functions | ✅ T1c |
| No anonymous administrative functions | Every admin RPC: authenticated-only + role check on line one | ✅ T2, T3a |
| No service-role key in frontend | Key lives only in Edge Function secrets. CI grep for `service_role` / `sb_secret_` in `src/` | ⏳ Phase 1 |
| No secrets in public tables | Invitation tokens stored as sha256 only, and the hash column is not granted. No API keys in the DB | ✅ T8 |
| Server-side authorization | All multi-step and privileged writes are `SECURITY DEFINER` RPCs with pinned `search_path` | ✅ T1d, T6, T7 |
| Input validation | CHECK constraints (lengths, ranges, regex for slug/phone/URL), score validation against snapshotted rules, timezone allow-list | ✅ T6a, T9 |
| Rate limiting | `private.enforce_rate_limit` on registration, cancellation, score submit/respond, invitations. Supabase Auth limits + Turnstile for auth | ✅ (DB) / ⏳ Turnstile |
| Secure credential management | Supabase project secrets + GitHub Actions secrets. Never in Readdy chat, never in the repo. Rotation in §7 | ⏳ Phase 1 |
| Audit logging | Append-only `audit_log` (trigger blocks UPDATE/DELETE) for every admin action, with before/after | ✅ T7 |
| Safe database migrations | Reviewed SQL in Git, transactional, local → dev → prod, tested in CI before prod | ✅ files / ⏳ CI |
| Documented rollback | Down script per migration, tested to zero and re-applied. Process in `09` §8 | ✅ |
| Backup and recovery | Supabase daily backups + weekly independent dump. Restore drill before launch | ⏳ Phase 6 |

## 2. The AoEAuthority lessons, made explicit

| Mistake pattern | Prevention here |
|---|---|
| Tables created in `public` silently inherit `GRANT ALL` to anon | `ALTER DEFAULT PRIVILEGES … REVOKE` runs before any table exists. Tests fail if anon has any write grant |
| Functions executable by anon by default | Default `EXECUTE` revoked. Explicit `GRANT … TO authenticated` per function. Test enumerates all public functions |
| `SECURITY DEFINER` functions hijackable via `search_path` | Every definer function has `set search_path = ''` and fully qualified names. Test enforces it |
| Helper functions exposed as RPC endpoints | Helpers live in `private`, which is **never** added to the API's exposed schemas |
| Trusting client-sent role/user IDs | Identity only from `auth.uid()`. Roles only from tables, never JWT user metadata. `players.user_id` is forced by trigger |
| Views bypassing RLS | All views `security_invoker = true` |
| RLS policies calling functions the caller can't execute (broken pages, or someone "fixes" it by disabling RLS) | Test T2c/T10 reads every anon-granted object as anon |

## 3. Supabase project hardening checklist (dev and prod)

- [ ] API exposed schemas: `public` only (never `private`)
- [ ] Run Supabase **Security Advisor** after each migration. Zero errors before prod
- [ ] Disable anonymous sign-ins, phone auth and unused providers
- [ ] Email confirmation ON, secure email change ON, leaked-password protection ON, min password 10
- [ ] Redirect URL allow-list exact (no wildcards in prod)
- [ ] Custom SMTP (Resend) with SPF/DKIM/DMARC
- [ ] CAPTCHA (Turnstile) on auth
- [ ] MFA required for platform admins
- [ ] Storage: no buckets in MVP. If added later, private bucket + RLS, image MIME/size limits
- [ ] Network restrictions on direct DB connections (Pro feature), limited to the CI egress if practical
- [ ] Separate prod and dev projects. Different passwords. Different keys

## 4. Frontend security

- Only the publishable key ships. Build fails if a secret-looking string is found.
- No `dangerouslySetInnerHTML` with user content. React escapes by default.
- `link_path` in notifications is restricted to internal paths (DB CHECK), so there are no open redirects.
- Content-Security-Policy via `.htaccess`: `default-src 'self'`, connect to the Supabase URL, fonts/icons from Google Fonts and cdnjs (current CDN dependencies), Turnstile.
- **Turn off production source maps** (`build.sourcemap: true` today), or upload them only to an error tracker.
- Hidden admin UI is cosmetic. The DB enforces everything.

## 5. Privacy

- Public payloads contain only directory columns. Email, phone, emergency contact and `user_id` are never exposed to anon (T1f, T4).
- Player profiles stay `noindex` (001A default) until a privacy decision is made.
- `show_stats_publicly` is enforced in views.
- Account deletion anonymises the profile when match history exists (`03` §6).
- The privacy policy must list: account email, profile fields, optional phone/emergency contact, match results, attendance, email delivery via Resend, hosting via Supabase (US region) and Hostinger.

## 6. Edge Function rules

- Verify the JWT. Re-check authorization in code. Validate the body with a schema.
- Use the service role only inside the function and only for the specific operation.
- `contact-form`: Turnstile verify, length limits, 5/hour/IP, no stored PII beyond the outgoing email.
- `delete-account`: requires a recent sign-in (reauthentication) and a typed confirmation.

## 7. Credential rotation and incident basics

- Rotate the DB password and secret keys on any suspected exposure, and on a schedule (yearly).
- If a key ever lands in Git or Readdy chat, treat it as leaked: rotate first, then scrub.
- Keep a one-page runbook: who to contact (Supabase, Hostinger), how to pause sign-ups, how to restore.

## 8. Pre-launch security audit (Phase 6 gate)

1. Supabase Security and Performance Advisors clean.
2. pgTAP suite (ported from `migrations/tests`) green in CI against a fresh DB.
3. Manual test: as anon, player, scorekeeper and admin, try every RPC with wrong IDs, try other users' rows, and replay requests.
4. Check that the built bundle contains no secrets.
5. Restore drill from backup to a scratch project.

## 9. Organisational risk

The Supabase org that will hold `usual-dinks-prod` also holds AoEAuthority and other projects. Anyone added to that org gets access to all of them. **Recommendation:** keep the org single-member. If collaborators join later, move Usual Dinks to its own org (project transfer is supported) before inviting them.
