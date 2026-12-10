# Reference snapshot of Readdy-owned 001A files (read-only)

Copied unchanged from the Prompt 001A export (`project-16738640.zip`, Version 2) so CI can
type-check `contract/frontend/` and run the statistics parity test without the frontend repo.

These are **not** the source of truth and must never be pushed to the frontend. When Readdy
changes any of them, refresh this snapshot in a backend PR (see docs/BD-TUD-002/12).

- src/types/league.ts — view models the adapter maps onto
- src/lib/stats.ts — browser statistics compared against the database views
- src/config/club.ts — standings rules (min games 3, win % then avg diff)
- src/mocks/demoLeague.ts — demonstration dataset ported into the dev seed
