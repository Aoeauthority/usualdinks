# 04 · Automated Test Results

BD-TUD-002 · December 10, 2026 · Claude Code

All results below are from one end-to-end run of `scripts/test-local.sh` against the local Supabase stack (Postgres 17 + GoTrue + PostgREST + Kong), the same script CI runs. Categories are counted separately and are **not** added into one headline number, because they measure different things.

## 1. Results by category

| Category | What it is | Checks | Passed | Failed | File |
|---|---|---|---|---|---|
| SQL workflow suite (BD-TUD-001, ported) | Assertions executed as `anon` / `authenticated` roles with real `auth.uid()` | 26 | 26 | 0 | `tests/database/01_security_and_workflow.sql` |
| SQL hardening + multi-league suite (new) | Two leagues, 14 identities, every brief scenario | 109 | 109 | 0 | `tests/database/02_hardening_multileague.sql` |
| Concurrency N7 | 24 players race for 3 spots | 1 scenario | 1 | 0 | `tests/concurrency/n7_registration_race.sh` |
| Concurrency N9 (new) | Confirm vs dispute of the same submission, 10 matches raced | 1 scenario | 1 | 0 | `tests/concurrency/n9_confirm_vs_dispute_race.sh` |
| HTTP API authorization (new) | Real GoTrue users and JWTs through Kong + PostgREST | 129 | 129 | 0 | `tests/api/api_authz.mjs` |
| Seed safeguards (new) | 11 refusals + positive seed + re-run refusal | 13 | 13 | 0 | `tests/seed/seed_guard_test.sh` |
| Frontend contract (new) | Strict type-check + unit checks of `contract/frontend` | 1 + 19 | 20 | 0 | `tests/frontend-contract/` |
| Statistics parity (new) | 001A stats vs adapter-loaded DB data vs DB views | see 10 | all | 0 mismatches | `tests/parity/parity_report.ts` |
| Supabase security advisor | Splinter security lints | 0 findings | — | — | `supabase db advisors` |
| Secret scan (repo) | Credential values in contract, tests, supabase, docs | 1 scan | 1 | 0 | `tests/secret-scan/scan_frontend.py` |
| Rollback / re-apply (new) | Catalog fingerprints before/after | 4 | 4 | 0 | `tests/rollback/rollback_test.sh` |
| Source-control backup (new) | Simulated Readdy overwrite + restore | 8 | 8 | 0 | `tests/source-control/snapshot_test.sh` |

Concurrency outcomes: N7 `registered=3 waitlisted=21 distinct_positions=21 max_position=21`. N9 `inconsistent=0 final=5 disputed=5 (of 10)`: both outcomes occurred, so the race was real, and every match ended in exactly one consistent state.

## 2. Checks run manually (not in CI), and why

| Check | Result | Why not in CI |
|---|---|---|
| Production `vite build` of the 001A source with the adapter overlaid, scanned for credentials (N8 on `out/`) | PASS: 0 credential values; `noindex, nofollow` still present in `out/index.html` | Needs the full Readdy frontend source; moves to the frontend repo's CI once it exists |
| Secret-scanner negative control (planted `sb_secret_…`, a `service_role` JWT, `.env.local`) | Detected all 3 (exit 1) | One-off proof the scanner works |
| Full 001A type-check with the adapter overlaid | 5 errors, **identical to the unmodified 001A source** (Readdy `Dispatch<SetStateAction>` typings in 3 pages); the adapter adds none | Readdy-owned files; `vite build` does not type-check |
| `supabase db lint` | 4 warnings, see 03 §4 | Informational |

## 3. Coverage of the brief's required scenarios

| Brief scenario | Checks |
|---|---|
| Unverified account writes | H1.1–H1.6, A7 |
| Cross-league data access / organizer privileges | H3.1–H3.19, H17.1, C1–C5, D1–D8 |
| Members-only visibility | H0.1, H4.1–H4.4, C1–C3 |
| Draft session/season visibility | H5.1–H5.5 |
| Private contact information | H6.1–H6.4, H3.3, H3.12, N2, C4 |
| Stats visibility preferences | H7.1–H7.3 (+ H7.2b by design) |
| Invitation expiry, revocation, token reuse | H8.6–H8.14, T8a, T8b |
| Scorekeeper vs organizer | H9.1–H9.6, D1, D3 |
| Session cancellation | H10.1–H10.3 |
| Registration deadline | H11.1 |
| Waitlist promotion | H12.1, H12.2, T5 |
| Concurrent registration | N7 |
| Concurrent confirm vs dispute | N9 |
| Duplicate submissions | N5 |
| Unauthorized corrections | H13.1–H13.4, N4, T7a |
| Notification ownership | H14.1–H14.5 |
| Rate-limit enforcement | H15.1, H15.2 |
| Placeholder-player creation | H2.1–H2.7 |
| Exact standings ties | H16.1, parity §4 |
| Unconfirmed results excluded | H16.2, N6 |
| Every exposed view tested for bypass | H4.1, H4.2, H17.1, H17.2 (inventory pinned at 5) |
| Multi-league fixtures, no leaks | Suite 02 and the API test both use two leagues |

## 4. How to reproduce

```bash
npm ci --prefix tests/frontend-contract
supabase start -x studio,imgproxy,vector,logflare,supavisor,edge-runtime,storage-api,realtime,postgres-meta
scripts/test-local.sh          # logs + api_authorization.csv + parity.md in ./test-results
```

## 5. Deviation from the BD-TUD-002 proposal

The proposal said "port to pgTAP". The suites stay as plain SQL assertion scripts that raise on failure, run with `psql` against the CLI-started stack. They are just as reproducible and need no extension. Converting to pgTAP (`supabase test db`) is optional later work.
