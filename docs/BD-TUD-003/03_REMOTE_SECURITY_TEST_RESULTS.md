# 03 · Remote Security Test Results

BD-TUD-003 · December 10, 2026 · Claude Code

**Status: the remote run is pending** (no dev project yet). Every remote check below already passes in a
**rehearsal against a fresh local Supabase stack**, using the same scripts, phases and order the remote
workflows use. CI repeats that rehearsal on every PR (`remote_rehearsal_preseed` and `remote_rehearsal_postseed`).
The "Remote" column is filled in from the `deploy-dev` and `seed-dev` run logs. Counts below are what each
runner printed. No count is combined or rounded up.

## 1. How the remote tests reach the real interfaces

- **Real Auth (GoTrue) and real PostgREST** at `https://<ref>.supabase.co`, with the project's publishable key.
- **Identities:** `@example.test` users are inserted over the dev database connection, the same way the
  guarded seed creates accounts. They then **sign in through the real Auth API with a password** and every
  request carries the real JWT. No service-role or secret key is used, so no key that bypasses RLS exists in CI.
- **Fixtures** are tagged with a per-run id. They cannot be deleted afterwards (the audit log is append-only by
  design), so they stay as fictional, tagged rows in the dev database. Check Z1 confirms this.
- **Fail closed:** `tests/lib/test-users.mjs` and `scripts/remote-verify.sh` refuse to run unless the API host
  is `<EXPECTED_REF>.supabase.co`, the DB URL names the same ref, and the database marker says `development:<ref>`.

## 2. Results by category

| Category | Runner | Local rehearsal (fresh stack) | Remote |
|---|---|---|---|
| Schema verification | `tests/remote/schema_verification.sql` | 22/22 PASS | _pending_ |
| Schema fingerprint vs CI-tested migrations | `scripts/schema-fingerprint.sh` | identical (689 lines) | _pending_ |
| SQL workflow suite (rolls back) | `tests/database/01_security_and_workflow.sql` | 26/26 PASS (also on a seeded DB) | _pending_ |
| SQL hardening suite (rolls back) | `tests/database/02_hardening_multileague.sql` | 109/109 PASS | _pending_ |
| Security advisor | `supabase db advisors --remote=<url> --type security` | 0 findings | _pending_ |
| Seed contents | `tests/remote/seed_contents.sql` | 12/12 PASS | _pending_ |
| API authorization + API concurrency | `tests/api/api_authz.mjs` | 133/133 PASS (local) | _pending_ (expected 128 checks + 2 NOT RUN, see §4) |
| Auth configuration and exposure | `tests/remote/exposure_checks.mjs` | 14/14 PASS, 2 NOT RUN (storage API not started locally; redirect list) | _pending_ |
| Statistics parity through the adapter | `tests/parity/parity_report.ts` | 0 mismatches | _pending_ |
| Performance advisor | `--type performance` (fails only on ERROR) | 0 errors; INFO only (unused and unindexed-audit-FK indexes, as in BD-TUD-002) | _pending_ |
| Preflight refusals | `tests/remote/preflight_test.sh` | 9/9 PASS | n/a (CI only) |

## 3. Brief §7 coverage map

| Requirement | Checks (remote mode) |
|---|---|
| Anonymous access restrictions | A1 (no apikey → 401), A8 (anonymous sign-in refused), C1–C5 anon column, D1–D9 anon column, V5, V7 |
| Unverified account restrictions | A7 (password sign-in refused before confirmation), X3, SQL hardening H1.x (verified-email restrictive policies, run as role) |
| Verified player access | C1–C4 member rows, D4 register, E1, E2 |
| Organizer access | C/D organizer rows (create session, invite, edit league), seed organizer |
| Scorekeeper access | C/D scorekeeper rows (reads yes, manage no) |
| Cross-league access denial | `otherorg` / `otherplayer` rows in C1–C5, D1–D8; V13 |
| Unauthorized role escalation | D6 (`league_admins` self-insert), D7 (`platform_admins` self-insert), A6 (forged `service_role` JWT), A6b (`alg=none`) |
| Private data isolation | C4 (`player_private` per role), B5/B6 (restricted columns), B1/B2 (private schema not exposed), B3 |
| Concurrent registration | **E1**: 6 members register at once through PostgREST for capacity 2 → exactly 2 registered, waitlist 1–4 |
| Score confirmation and disputes | **E2**: confirm and dispute fired at the same instant on 3 matches → each match ends final-with-games or disputed-without, never mixed |
| JWT expiration and invalid tokens | A2 (garbage), A3 (payload changed), A4 (signature changed), A6, A6b; X6c (refresh token dead after global sign-out). A5 (validly signed but expired) is **not run remotely**, see §4 |
| PostgREST permissions | D1–D9, B5, B6, V5–V7 |
| GraphQL exposure | B4 (introspection returns nothing), X9 / V19 (`pg_graphql` absent) |
| Realtime exposure | B7 / X8 / V20 (no table in `supabase_realtime`) |
| Storage permissions | X7a (0 buckets), X7b (0 storage policies), X7c (anonymous bucket creation refused) |
| Statistics parity | parity report through the adapter as a signed-in member, against the DB views |

## 4. Tests that cannot be performed remotely, and why

| Test | Reason | Covered instead by |
|---|---|---|
| A5 expired-but-validly-signed JWT | Forging one needs the project's JWT signing secret. It is deliberately not given to CI for the hosted project. Hosted projects may use asymmetric signing keys | Local suite (A5 + control A5a, HS256 with the local secret); A2–A4, A6, A6b remotely |
| A9 email-link redirect allow-list | Needs a readable inbox. Hosted dev email is delivered only to organization members (Shawn) | Local Mailpit test (A9a–A9c); manual check 02 §5 |
| Secure email change double confirmation | Same: email only | Manual check 02 §5 |
| SQL-role concurrency suites N7/N9 | They insert fixed-id fixtures that cannot be removed again (append-only audit) | API-level E1/E2 run remotely instead, through the real interfaces |
| Dashboard-only advisors (for example leaked-password protection) | Not part of the CLI's SQL lints | Read through the Supabase connection and recorded here; leaked-password protection is a paid-plan feature, documented and not bought |

## 5. Local run on this branch (all categories)

`scripts/test-local.sh` on a fresh stack, December 10, 2026:

| Category | Result |
|---|---|
| sql_workflow_suite | 26/26 |
| sql_hardening_suite | 109/109 |
| concurrency_n7 | registered=3, waitlisted=21, positions 1–21 unique |
| concurrency_n9 | 0 inconsistent of 10 |
| api_authorization | 133/133 |
| seed_guard | 13/13 |
| frontend_contract_and_parity | strict type-check + 24/24, 0 parity mismatches |
| advisors_security | 0 findings |
| secret_scan_repo | PASS (wider scope: `.sh/.sql/.py/.toml`, `scripts/`, `.github/`) |
| readdy_prompts | 5 prompts current and under 18,000 characters |
| source_control_backup | 8/8 |
| rollback | 4/4 |
| preflight_refusals | 9/9 |
| remote_rehearsal_preseed / _postseed | all PASS (table in §2) |
