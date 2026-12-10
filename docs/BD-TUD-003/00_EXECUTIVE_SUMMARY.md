# 00 · Executive Summary: BD-TUD-003

December 10, 2026 · Claude Code · Draft [PR #3](https://github.com/Aoeauthority/usualdinks/pull/3), stacked on PR #2

## Outcome

All local preparation for the remote development environment is **done, tested and rehearsed**. The **remote
deployment has not happened yet.** It is waiting on Shawn to:
1. create the free `Usual Dinks` organization and the `usual-dinks-dev` project;
2. add the GitHub settings;
3. merge PRs #1 → #2 → #3;
4. authorize the runs.
`OWNER_SETUP_GUIDE.md` gives the exact steps. Nothing was created, bought, deployed or published.

## What was built

| Area | Result |
|---|---|
| PR review | PR #1, #2 and #3 form a clean linear stack. Merge in order with **merge commits**. CI is green on PR #2. No workflow can deploy on merge, and no remote reset exists anywhere. **Finding: the repo is public** (decision card sent) |
| Owner setup | Step-by-step Supabase and GitHub guide. The deploy uses the **session pooler** (GitHub runners are IPv4-only; the direct connection is IPv6-only without a paid add-on) |
| Fail-closed preflight | 8 identity checks before any remote operation: typed ref, authorization box, exact pooler string for that ref, no foreign objects, no real accounts, marker, migration history, owner and `main` only. 9 refusal tests |
| Workflows | `deploy-dev` (migrations 0001–0007 + 0009, marker, deployment record, schema verification), `seed-dev` (guarded seed + live tests), `verify-dev` (re-run anytime). All manual |
| Remote verification | Schema verification (22 checks), schema fingerprint against the CI-tested migrations (689 lines), both SQL suites, API authorization with **real Auth and PostgREST and no service-role key**, API-level concurrency (registration race; confirm-vs-dispute race), auth and exposure checks (providers, anonymous sign-in, email confirmation, password policy, sessions, Storage, Realtime, GraphQL), statistics parity, and both advisors |
| Seed | Now covers waitlists, a late cancellation, every attendance outcome, a score awaiting confirmation, a dispute, and an open invitation (league 2). League 1 stays identical to the 001A preview (parity 0 mismatches) |
| Frontend package | Auth provider (sign-up with confirmation, sign-in, reset, email change, recovery), protected and organizer routes, all player and organizer writes with user-facing errors, signed-in queries. Strict type-check plus 24 unit checks. **5 copy-ready Readdy prompts**, each under 18,000 characters, generated from the tested code |
| Recovery | Forward-only migrations. A failing migration rolls back cleanly (verified). Manual, owner-only rollback for 0009. The dev project is disposable and rebuilt in about 10 minutes |

## Tests (local, fresh stack; nothing inflated)

SQL workflow 26/26 · SQL hardening 109/109 · API authorization 133/133 · seed guard 13/13 · frontend contract
24/24 + strict type-check · parity 0 mismatches · N7 registered 3 of 24 · N9 0 inconsistent of 10 · security advisor
0 · secret scan PASS (wider scope) · Readdy prompts current and under the limit · source control 8/8 · rollback 4/4 ·
preflight refusals 9/9 · remote rehearsal (pre-seed and post-seed) all PASS. **Remote results: pending.**

## Cannot be tested remotely (documented in 03 §4)

- A validly signed but expired JWT: needs the signing secret, which is withheld from CI.
- Email-link redirect allow-list and secure email change: dev email reaches only Shawn, so these are a 10-minute manual check.
- SQL-role N7/N9: replaced remotely by the API-level E1/E2.

## Decisions and actions for Shawn

1. Repo visibility: private (recommended) or public.
2. Create the organization, project and GitHub settings (guide).
3. Merge #1 → #2 → #3.
4. Tell me the ref, so I can open the seed allow-list PR.
5. Run `deploy-dev`, then `seed-dev`.
6. Do the manual auth checks.
7. Send the Readdy prompts.
