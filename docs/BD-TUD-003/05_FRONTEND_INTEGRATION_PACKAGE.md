# 05 · Frontend Integration Package (Readdy ↔ usual-dinks-dev)

BD-TUD-003 · December 10, 2026 · Claude Code

The canonical source is `contract/frontend/` in `Aoeauthority/usualdinks`. CI type-checks it in strict mode
against a snapshot of the 001A frontend and unit-tests it (24 checks). Readdy receives it through the five
prompts in doc 06, which embed these files verbatim and are regenerated and checked by CI.

## 1. Environment configuration

| Variable | Value | Secret? |
|---|---|---|
| `VITE_SUPABASE_URL` | `https://<usual-dinks-dev ref>.supabase.co` | No (public) |
| `VITE_SUPABASE_PUBLISHABLE_KEY` | `sb_publishable_…` from **Project Settings → API Keys** (or the legacy `anon` key) | No. Designed for browsers; RLS protects the data |
| `VITE_LEAGUE_SLUG` | `usual-dinks` | No |
| `VITE_DATA_SOURCE` | `supabase` (default). `demo` works only in non-production Vite modes | No |

**Never in the frontend:** the secret key (`sb_secret_…`), the `service_role` key, the database password,
or the connection string. `src/lib/supabase.ts` refuses a secret-looking key at start-up
(`assertPublicKey`), and CI scans production builds for credential values. A 001A production build with the
contract overlaid was built and scanned clean in this BD, with noindex preserved.

## 2. What each file does

| File | Purpose | Prompt |
|---|---|---|
| `src/lib/supabase.ts` | Browser client: PKCE, persisted session, auto refresh, public key only | P1 |
| `src/data/errors.ts` | `DataError` kinds: config, network, unauthorized, not_found, rate_limited, server | P1 |
| `src/data/dataSource.ts` | `supabase` vs `demo`. A production build cannot enable demo | P1 |
| `src/data/repository.ts` | `getClubData()` as an async repository. **Never falls back to demo data** | P2 |
| `src/data/adapters/demo.ts` | Explicit demo mode for local design work | P1 |
| `src/hooks/useClubData.ts` | Same fields as 001A + `status`, `error`, `retry()` | P2 |
| `src/data/adapters/supabase.ts` | Reads the club through PostgREST (RLS) and maps it to 001A view models | P2 |
| `src/auth/redirects.ts` | `/auth/callback` URLs, `safeNextPath` (no open redirects), `signInPath` | P3 |
| `src/auth/AuthProvider.tsx` | Session, profile (`get_my_profile`), sign up/in/out, reset, email change, recovery | P3 |
| `src/auth/guards.tsx` | `RequireAuth`, `RequireVerified`, `RequireOrganizer`, `leagueAccess()` | P3 |
| `src/data/actions.ts` | Every write: profile, contact details, preferences, invitations, RSVP, scores, organizer RPCs; `toActionError` | P4 |
| `src/hooks/useAction.ts` | Pending, error and done state for one write; ignores double clicks | P4 |
| `src/data/queries.ts` | Signed-in reads: open score submissions, session roster, invitations, notifications | P5 |

## 3. Requirements → implementation

| Brief §8 item | Implementation |
|---|---|
| Supabase client configuration | `getSupabase()`: `persistSession`, `autoRefreshToken`, `detectSessionInUrl`, `flowType: 'pkce'` |
| Public project URL / publishable key | `readSupabaseConfig()` validates https and rejects privileged keys |
| Authentication provider | `<AuthProvider>` + `useAuth()`. Email and password only |
| Session management | supabase-js refreshes tokens. `onAuthStateChange` drives `status` (`loading`, `signed_out`, `signed_in`, `password_recovery`, `error`). Global sign-out is offered |
| Data adapter | `getRepository()` → Supabase adapter (P2) |
| Loading states | `useClubData().status === 'loading'` shows skeletons; guards take a `loading` element; `useAction().pending` |
| Error states | Typed `DataError` / `ActionError` with user-facing messages; pages render them (P2 §2). **No silent demo fallback** (unit tests F18, F19) |
| Protected routes | `RequireAuth` on `/dashboard`, `/profile`, `/settings`; signed-out visitors go to `/sign-in?next=…` |
| Organizer authorization | `RequireOrganizer` + `leagueAccess()` (scorekeeper < admin < owner, per league; F22). **The database is the authority.** Guards only choose screens |
| Player registration | Sign up → confirm → `createMyPlayerProfile()` → `/join?token=` → `acceptInvitation()`; RSVP through `registerForSession()` / `cancelRegistration()` |
| Profile management | `updateMyPlayerProfile`, `saveMyContactDetails`, `saveMyPreferences`; password and email change through `AuthProvider` |
| Environment configuration | §1 above |

## 4. New routes (Readdy adds them; design stays theirs)

| Route | Access | Prompt |
|---|---|---|
| `/auth/callback` | public | P3 |
| `/join?token=…` | public, then signed in | P4 |
| `/organizer/*` | `RequireOrganizer` | P5 |
| `/dashboard`, `/profile`, `/settings` | `RequireAuth` (existing pages) | P3 |

After Readdy's preview URL is known, add `https://<preview-host>/auth/callback` to the dev project's Redirect
URLs (Shawn, **Authentication → URL Configuration**), and tell Claude Code so doc 02 can be updated.

## 5. Organizer workspace coordination

001A has no organizer route. Prompt P5 is written to work either way:
- If the separate organizer-workspace assignment has already built screens, Readdy keeps their design and
  only wires the controls to the functions named in P5.
- If it hasn't, Readdy builds only the listed controls, in the existing style.

I could not find that assignment's text in this project. If it defines different screens, send it to me and I
will align P5 (the functions in `actions.ts`/`queries.ts` do not change).

## 6. Known limits (by design, for now)

- **Invitations are shared as links** that the organizer copies. Automatic invitation email waits for the transactional-email phase (Resend).
- **Scorekeepers can enter scores and attendance, nothing else.** This is enforced in the database and mirrored in the UI.
- **Ratings stay deferred** (0008 not applied). `skillRating` is always `null`.
- **Realtime is not used.** Pages refresh with `retry()` after a write.
