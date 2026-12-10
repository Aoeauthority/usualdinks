# 04 · Development Seed Verification

BD-TUD-003 · December 10, 2026 · Claude Code

**Status:** the seed is final and verified locally (`seed_contents` 12/12, parity 0 mismatches). The remote
load runs in `seed-dev` after `deploy-dev`. All data is fictional. All accounts are `@example.test`, which
is a reserved, undeliverable domain.

## 1. What the dataset contains

| Need (brief §6) | Where | Rows |
|---|---|---|
| Multiple leagues | The Usual Dinks demo league (`usual-dinks`) + Lakeside Test Club (`lakeside-test-club`) | 2 leagues, both members-only and invite-only |
| Organizer permissions | `organizer@` owner of league 1, `scorekeeper@` scorekeeper of league 1, `other.organizer@` owner of league 2, `platform.admin@` platform admin | 4 staff identities |
| Player permissions | `player.alpha@` (claimed Player Alpha, league 1), `other.player@` (claimed Lakeside One, league 2) and unclaimed placeholder players | 9 + 6 players |
| Sessions | 4 completed (league 1, identical to the 001A mock data), 2 completed + 1 upcoming (league 2) | 7 |
| Registrations | Every completed session plus the upcoming one | 42 |
| Waitlists | Upcoming Lakeside session, capacity 4: 4 registered and 2 waitlisted at positions 1, 2 | 2 waitlisted |
| Late cancellation | Lakeside Five cancelled 90 minutes before start (`late_cancel = true`) | 1 |
| Attendance | Lakeside session of Nov 22: present, late, no-show, excused | 4 outcomes |
| Doubles matches | 18 final (league 1, identical to 001A) + 1 final (league 2) | 19 final |
| Score confirmation | Match `f000…102`: submitted by Lakeside One **through the real `submit_match_score` RPC** and awaiting the opponents | 1 awaiting |
| Disputes | Match `f000…103`: submitted through the RPC, disputed by an opponent with a reason | 1 disputed |
| Standings and statistics | League 1: 8 ranked players, identical to the 001A preview (parity report) | 8 rows |
| Invitations | One open member invitation in league 2, created through `create_member_invitation`. Token discarded, no email | 1 |

All the workflow-state data lives in **league 2**, so league 1 stays identical to the 001A mock data and the
parity report keeps comparing like with like. Pending and disputed scores never count toward standings, and the
parity run confirms league 1's standings are unchanged.

Files: `supabase/seed/run_dev_seed.sql` (entry point, one transaction) → `00_guard.sql` →
`seed_dev_demo_league.sql` → `10_test_accounts_and_second_league.sql` → `20_workflow_states.sql` (new).

## 2. The seed cannot run against production

Layered guards. Any one refusal aborts the single transaction with nothing written:

| Layer | Rule |
|---|---|
| Workflow | `seed-dev`: manual, `main` only, owner only, typed ref, authorization box, development environment |
| Preflight | `scripts/dev-preflight.sh seed`: session-pooler string for the expected ref; marker must be `development:<ref>`; **zero** non-test accounts; no foreign objects |
| Wrapper | `scripts/seed-dev.sh development <ref>`: the DB URL must contain the ref |
| SQL guard 1 | The target must be declared (`local` or `development`) |
| SQL guard 2 | The database marker must exist and equal the target. **A `production` marker always refuses, and that marker can never be changed or removed** (trigger from 0009) |
| SQL guard 3 | For development, the expected ref must equal the marker's ref **and** be on the allow-list in `00_guard.sql`. The allow-list changes only through a reviewed PR and is empty until `usual-dinks-dev` exists |
| SQL guard 4 | Every existing account must be `@example.test` |
| SQL guard 5 | No league may exist yet: seed only a freshly migrated database |

Tested by `tests/seed/seed_guard_test.sh` (13/13), which covers missing target, missing marker, production marker,
mismatched ref, ref not on the allow-list, real account present, existing data, and the production marker's
permanence. A check on `example.test` addresses alone is explicitly **not** the safeguard: rules 1–3 and 5 are.

## 3. Remote steps

1. Once Shawn tells me the ref, I open a one-line PR adding it to `v_allowed_refs` in `00_guard.sql`. Shawn merges it.
2. Shawn runs **Actions → seed-dev**, types the ref and ticks the box.
3. The job seeds, then runs `remote-verify.sh post-seed`: seed contents, API, exposure, parity and advisors.
4. The results are recorded in doc 03 and in the table below.

| Check | Local | Remote |
|---|---|---|
| Seed applied in one transaction | yes | _pending_ |
| `seed_contents` (12 checks) | 12/12 | _pending_ |
| Parity (league 1 vs 001A) | 0 mismatches | _pending_ |
