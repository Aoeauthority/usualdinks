# 06 · League and Session Operations

Goal: be genuinely useful to **one real local group** first: The Usual Dinks, about 20 players, Saturday sessions in Central Florida, rotating-partner doubles in rounds across a few courts. Everything multi-league is modeled but not exposed in the UI until needed.

## 1. Workflows

### Create league (one-time)
Platform admin calls `admin_create_league(slug, name, timezone)` → caller becomes owner, audited. Then sets visibility (`public` recommended for a local group) and default scoring rules.

### Venues and courts
League admin adds venues (name, address, maps link) and court labels ("Court 1"…). Courts are archived, never deleted once used.

### Seasons and divisions
Season = date range + optional scoring override. Status flow `draft → registration → active → completed → archived`. Drafts are invisible to players. Divisions are optional. A casual group can run one season with no divisions.

### Scheduling sessions
Admin creates a `play_session`: title, venue, start/end, capacity (blank = no limit, likely the norm for this club), planned rounds, play style, waitlist on/off, optional registration window and late-cancel cutoff. Saved as `draft`, then published (`scheduled`). **MVP: one-off sessions plus "duplicate session" in the UI.** Recurring series (every Tuesday) wait for Phase 3b. Duplicating covers the need without recurrence-rule complexity.

### Registration, capacity and waitlist
`register_for_session` (player):
1. Must be signed in, have a profile, and be an active league member.
2. Session must be `scheduled`, inside the registration window and not started.
3. Locks the session row, counts `registered`, and inserts `registered` or `waitlisted` (next position). If the waitlist is off and the session is full, it errors.
4. Idempotent: registering twice returns the current state.

### RSVP mapping to the existing UI

"I'm in" calls `register_for_session`. "Can't make it" calls `cancel_session_registration`, which records a `declined` row even with no prior RSVP. No row means "Not responded". All three states already exist in `SessionCard`.

### Cancellations
`cancel_session_registration` (player): allowed until start. After `cancel_cutoff_at` it is flagged `late_cancel` (visible to admins, no penalty in MVP). If a registered player cancels, **the first waitlisted player is promoted automatically** and notified in-app and by email if opted in (test T5).

`admin_remove_registration` (reason required, audited) also promotes. `admin_cancel_session` (reason required) notifies everyone registered or waitlisted.

### Attendance
Scorekeeper+ marks `present | late | no_show | excused` from a check-in list on the session page (`admin_set_attendance`, audited). It feeds future no-show reporting. There are no automatic penalties in the MVP.

### Court assignment and match generation
MVP: **staff create matches manually** on the session page: pick 4 checked-in players → sides → court → `admin_create_match`. A "suggest pairings" helper is client-side only and simply proposes rotating partners. Staff still confirm, so there is no server-side generator to secure.

Phase 4b: server-side round-robin and "king of the court" generators as RPCs.

### Score entry and standings
See `05`. Standings update instantly because they are views.

### Notifications

| Event | In-app | Email (if opted in) | MVP |
|---|---|---|---|
| Waitlist promotion | ✅ | ✅ | Yes |
| Session cancelled | ✅ | ✅ | Yes |
| Score needs your confirmation | ✅ | ✅ | Yes |
| Score disputed (to admins) | ✅ | ✅ | Yes |
| Score corrected | ✅ | — | Yes |
| Session reminder (24h before) | ✅ | ✅ | Phase 3b (pg_cron) |
| Admin invitation | — | ✅ | Yes |

Email delivery: RPCs mark rows `email_status = 'queued'`. The `send-notification-emails` Edge Function (service role, scheduled every 5 minutes via pg_cron + pg_net) sends via Resend and marks them `sent`/`failed`. Volume is well inside Resend free limits (3,000/month, 100/day, verified).

## 2. MVP scope

| In the MVP (pilot-ready) | Later |
|---|---|
| Accounts, verification, reset, magic link | Google sign-in (if wanted) |
| Player profiles + private contact + preferences | Profile photos via Storage (use URL/initials first) |
| One league, public visibility | Multiple leagues UI, members-only leagues |
| Venues, courts | Court booking/availability |
| Seasons (optional divisions) | Division promotion/relegation |
| One-off sessions + duplicate | Recurring series |
| Registration, capacity, waitlist auto-promotion | Paid registration (Stripe) |
| Cancellation with late flag | No-show penalties |
| Attendance check-in | Self check-in via QR |
| Manual match creation | Auto pairing / round-robin generator |
| Player score submit + opponent confirm + disputes | Auto-finalize timer (decision) |
| Staff entry/correction with audit | Bulk CSV import of historic results |
| Standings, career stats, partners, head-to-head | Ratings (Glicko-2), rating history charts |
| In-app + email notifications | Push/SMS |
| Admin invitations | Commercial multi-league onboarding, billing |

## 3. Realistic pilot definition

The MVP is "done" when one group can run four consecutive weekly sessions with real players. That means sign-up, registration with a waitlist, check-in, recording scores with confirmation, and a standings page that players trust, with no admin touching SQL.
