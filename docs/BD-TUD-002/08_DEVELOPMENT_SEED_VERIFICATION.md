# 08 · Development Seed Verification

BD-TUD-002 · December 10, 2026 · Claude Code

## 1. Contents (all fictional)

| Part | File | Contents |
|---|---|---|
| 001A dataset | `supabase/seed/seed_dev_demo_league.sql` | League **The Usual Dinks** (members-only, invitation-only), season 2026, venue, 2 courts; 9 players (Player Alpha … India, India inactive) as unclaimed placeholders; 4 sessions (3 completed, 1 upcoming) with RSVPs; **18 final matches** with scores, identical to `src/mocks/demoLeague.ts` |
| Test accounts + second league | `supabase/seed/10_test_accounts_and_second_league.sql` | 6 `@example.test` accounts: platform admin, organizer (owner), scorekeeper, `player.alpha` (claims Player Alpha), other-league organizer, other-league player. League **Lakeside Test Club** with 4 players, 1 session, 1 final match |
| Guard | `supabase/seed/00_guard.sql` | Runs first, inside the same transaction |
| Entry point | `supabase/seed/run_dev_seed.sql` via `scripts/seed-dev.sh` | |

Test accounts get random passwords that are never recorded. Locally, sign in by magic link; the email lands in Mailpit (`http://127.0.0.1:54324`). No real member names, emails or phone numbers appear anywhere.

## 2. Safeguards against loading into production

An `@example.test` check alone is not relied on. The seed refuses unless **all** hold:

1. The runner declared the target explicitly (`seed_target` = `local` or `development`).
2. The database has an **environment marker** (`private.environment`) for that same target. A database marked `production` can never be seeded, and that marker can never be changed or removed.
3. For `development`: the runner passed the expected **project ref**, it equals the marker's ref, **and** it is on the allow-list inside `00_guard.sql` (empty today; a ref is added only by a reviewed PR).
4. No non-test accounts exist.
5. No league data exists yet (seed only a freshly migrated database).

Plus wrapper checks: `local` only targets `127.0.0.1`/`localhost`; `development` requires the connection string to contain the ref. Automatic seeding is off in `config.jsonc`, so `supabase db reset` / `db push --include-seed` cannot run it.

## 3. Refusal and positive tests (`tests/seed/seed_guard_test.sh`): 13/13 PASS

| ID | Scenario | Result |
|---|---|---|
| S1 | No target declared | refused |
| S2 | Target "production" | refused |
| S3 | No environment marker | refused |
| S4 | Database marked production | refused |
| S5 | Target/marker mismatch | refused |
| S6 | Wrong project ref | refused |
| S7 | Ref not on allow-list | refused |
| S8 | A real (non-test) account present | refused |
| S9 | League data already present | refused |
| S10 | Deleting a production marker | blocked |
| S11 | `local` wrapper pointed at a remote host | refused |
| S12 | Clean local DB | seeded: 9 players, 4 sessions, 18 final matches, 2 leagues, 0 real accounts |
| S13 | Running it again | refused, data unchanged |

## 4. Reproducibility

`supabase db reset && scripts/seed-dev.sh local` always produces the same rows (fixed UUIDs). The statistics produced from it match the 001A mock exactly (see 10).
