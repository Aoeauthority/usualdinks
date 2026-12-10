# 03 · Migration Verification

BD-TUD-002 · December 10, 2026 · Claude Code

## 1. Active migration sequence

| # | File | Status |
|---|---|---|
| 0001 | `20261210000100_foundation_and_privileges.sql` | unchanged since BD-TUD-001 |
| 0002 | `20261210000200_players_leagues_roles.sql` | unchanged |
| 0003 | `20261210000300_venues_seasons_sessions.sql` | unchanged |
| 0004 | `20261210000400_matches_and_scoring.sql` | unchanged |
| 0005 | `20261210000500_notifications.sql` | unchanged |
| 0006 | `20261210000600_rpc_functions.sql` | unchanged |
| 0007 | `20261210000700_stats_views.sql` | unchanged |
| **0009** | `20261210000900_security_hardening.sql` | **new** |
| 0008 | `supabase/deferred/20261210000800_ratings_phase5.sql` | **not in the active directory; never applied** (ratings deferred) |

0001–0007 were not rewritten: every fix is additive in 0009, so the files stay valid if any environment already has them. Once the dev database is established, migrations are append-only.

## 2. Where it was validated

The **real local Supabase stack** from Supabase CLI 3.6.0, not a plain Postgres:

- `supabase/postgres:17.12.0.006` (the hosted image), GoTrue (Auth), PostgREST, Kong gateway, Mailpit
- Started with `supabase start -x studio,imgproxy,vector,logflare,supavisor,edge-runtime,storage-api,realtime,postgres-meta`. Those services were excluded only because their images could not be pulled through this sandbox's network proxy. None are used by these migrations. Realtime is discussed in 13.
- `supabase db reset` applies 0001→0007→0009 cleanly (no errors; one notice: `pg_graphql` not present locally).

## 3. Rollback and clean re-apply (`tests/rollback/rollback_test.sh`)

Uses a catalog snapshot (`tests/rollback/catalog_snapshot.sql`) that fingerprints functions (source, owner, ACL, `search_path`, SECURITY DEFINER), policies, relation and column ACLs, columns, constraints, triggers, indexes, enums, default privileges and extensions.

| Check | Result |
|---|---|
| R1 · 0009 down restores the **exact** 0001–0007 catalog (compared with `db reset --version 20261210000700`) | PASS |
| R2 · re-applying 0009 after its rollback reproduces the clean-reset catalog | PASS |
| R3 · every down script, newest first (0008 skipped), leaves no tables, views, functions or `private` schema | PASS |
| R4 · re-applying 0001→0009 from files after full rollback equals a clean reset | PASS |

The 0009 down script is **destructive** for data that only 0009 makes possible (member invitations, the environment marker). Take a backup first. It does not re-create `pg_graphql`.

## 4. Static analysis

| Tool | Result |
|---|---|
| `supabase db advisors --type security` (Splinter lints, local) | **0 findings at any level** |
| `supabase db advisors --type performance` | 6 WARN `multiple_permissive_policies` (accepted, see 13 §4); 34 INFO `unused_index` (empty database; expected); 9 INFO `unindexed_foreign_keys` on audit-only columns (`created_by`, `granted_by`, …; accepted at club scale) |
| `supabase db lint` (plpgsql_check) | 2 "never read variable `v_uid`" (the call is for its side effect: auth + verification); 2 "text → `match_status`" return casts in `respond_to_score_submission` (correct at runtime; tidy in a later migration) |

## 5. Remote verification: NOT DONE

No remote migration was applied. The `Usual Dinks` organization and `usual-dinks-dev` project do not exist yet (the only org visible to my Supabase connection is the existing paid org that holds AoEAuthority). See `06_SUPABASE_CONFIGURATION.md` §5 for the exact remote procedure and the checks to run once Shawn approves.
