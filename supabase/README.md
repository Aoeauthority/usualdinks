# Supabase project (The Usual Dinks backend)

**Not applied to any remote Supabase project yet.** Developed and tested on the real local
Supabase stack (Supabase CLI 3.6.0: Postgres 17, GoTrue, PostgREST, Kong). See
`docs/BD-TUD-002/` for verification details.

| # | File | Contents |
|---|---|---|
| 0001 | `migrations/20261210000100_foundation_and_privileges.sql` | Revoke default grants, `private` schema, enums, platform admins, append-only audit log, rate limiter |
| 0002 | `migrations/20261210000200_players_leagues_roles.sql` | Players (public/private/preferences), leagues, admins/members, invitations, auth helpers, RLS |
| 0003 | `migrations/20261210000300_venues_seasons_sessions.sql` | Venues, courts, seasons, divisions, sessions, registrations (RSVP, waitlist, attendance) |
| 0004 | `migrations/20261210000400_matches_and_scoring.sql` | Teams, matches, participants, official games, submissions, confirmations |
| 0005 | `migrations/20261210000500_notifications.sql` | Notifications + email queue state |
| 0006 | `migrations/20261210000600_rpc_functions.sql` | All server-side writes |
| 0007 | `migrations/20261210000700_stats_views.sql` | Standings/stat views (mirror 001A `src/lib/stats.ts`, with shared ranks for exact ties) |
| **0009** | `migrations/20261210000900_security_hardening.sql` | BD-TUD-002: DB-level email verification, placeholder hardening, cross-league integrity, invitation-based membership, members-only default, audit TRUNCATE guard, environment marker, GraphQL removal, FK indexes |
| 0008 | `deferred/20261210000800_ratings_phase5.sql` | **Deferred. Never applied** (ratings postponed) |

- `rollback/`: one down script per migration (run newest first). Verified by `tests/rollback/rollback_test.sh`.
- `seed/`: development seed (001A dataset + test accounts + a second fictional league). Never loaded automatically; run `scripts/seed-dev.sh local`. Guarded; see `docs/BD-TUD-002/08_DEVELOPMENT_SEED_VERIFICATION.md`.
- `config.jsonc`: local stack configuration (auth hardened; only `public` exposed; seeding off).

## Run everything locally

```bash
supabase start -x studio,imgproxy,vector,logflare,supavisor,edge-runtime,storage-api,realtime,postgres-meta
npm ci --prefix tests/frontend-contract
scripts/test-local.sh
```

Migrations are append-only once the dev database exists: fix forward with a new migration.
