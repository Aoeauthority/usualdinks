#!/usr/bin/env python3
"""Builds the copy-ready Readdy prompts for BD-TUD-003 from the canonical contract files.

  python3 scripts/build-readdy-prompts.py          # (re)write docs/BD-TUD-003/readdy-prompts/*.md
  python3 scripts/build-readdy-prompts.py --check  # CI: fail if a prompt is stale or >= 18,000 characters

Each prompt embeds contract files VERBATIM from contract/frontend, so what Readdy pastes is exactly
what CI type-checks and tests. Never edit the generated prompt files by hand.
"""
import pathlib, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "contract" / "frontend"
OUT = ROOT / "docs" / "BD-TUD-003" / "readdy-prompts"
LIMIT = 18_000

RULES = """Ground rules (apply to this whole prompt):
- Keep the approved design exactly: same layout, colours, typography, navigation and copy unless this prompt names a change.
- Create the files below EXACTLY as given, character for character. Do not rewrite, reformat, "improve" or regenerate them. If something does not compile, stop and report the error instead of changing the file.
- Do not add npm packages. Do not use Readdy's Supabase/database features to create tables, policies, functions or storage.
- Never put a secret key, service_role key or database connection string anywhere in the frontend. Only VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY are allowed.
- Never show demo/sample data when a request fails. Show the error state described here instead.
- Keep <meta name="robots" content="noindex, nofollow"> in index.html.
- Never connect Readdy's GitHub Push to the Aoeauthority/usualdinks repository.
"""

def files_block(paths):
    parts = []
    for rel in paths:
        body = (SRC / rel).read_text()
        lang = "tsx" if rel.endswith(".tsx") else ("ts" if rel.endswith(".ts") else "")
        parts.append(f"### File: `{rel}`\n\n```{lang}\n{body.rstrip()}\n```\n")
    return "\n".join(parts)

PROMPTS = [
  ("P1_data_layer_part_1.md", "Connect to the Supabase development backend: data layer (part 1 of 2)", """
Goal: replace the fictional data source with the real backend, without changing how any page looks.
This is part 1 of 2. Add these files now. Nothing uses them yet, so every page keeps working exactly as before.
Part 2 adds the adapter, switches the data source and adds the page states.

Steps:
1. Create or replace each file below with exactly the content given.
2. Create `.env.example` at the project root with exactly the content given.
3. In Readdy's environment settings for the PREVIEW, set these four values (all public; Shawn supplies the two Supabase values from the usual-dinks-dev project's API Keys page):
   VITE_SUPABASE_URL=https://<project-ref>.supabase.co
   VITE_SUPABASE_PUBLISHABLE_KEY=<publishable key, starts with sb_publishable_>
   VITE_LEAGUE_SLUG=usual-dinks
   VITE_DATA_SOURCE=supabase
4. Do not change any page yet.
""", [".env.example", "src/lib/supabase.ts", "src/data/errors.ts", "src/data/dataSource.ts", "src/data/adapters/demo.ts"]),

  ("P2_data_layer_part_2_and_page_states.md", "Connect to the Supabase development backend: adapter and page states (part 2 of 2)", """
Goal: finish the data connection from part 1 and give every data-driven page a loading and an error state.

Steps:
1. Create `src/data/adapters/supabase.ts`, and replace `src/data/repository.ts` and `src/hooks/useClubData.ts`, with exactly the content below.
2. The new `useClubData()` keeps every field pages already use and adds `status` ('loading' | 'ready' | 'error'), `error` and `retry()`. On every page that calls it (home, schedule, session detail, players, player profile, standings, stats, matches, dashboard):
   - Loading: while status === 'loading', show a skeleton in place of each data section, in the existing card style. Not the empty-state text.
   - Error: when status === 'error', show one small panel in the page's existing style:
     * error.kind 'unauthorized' or 'not_found' -> "This club's pages are for members. Sign in with your invited account." with a link to /sign-in
     * 'network' -> "We can't reach the server right now." with a Try again button that calls retry()
     * 'rate_limited' -> "Too many requests. Please try again in a minute."
     * anything else -> "Something went wrong." with a Try again button
   - Empty: keep the existing empty states (status === 'ready' with no rows).
3. Demo banner: in src/components/feature/Layout.tsx (and anywhere else) replace CLUB.demoMode with isDemo from useClubData(). Then set demoMode: false in src/config/club.ts.
4. Standings ties: in src/lib/stats.ts computeStandings(), players with identical win %, average point differential and games played share a rank (1, 1, 3, ...), matching the database.

Check before finishing: signed out, /standings shows the members-only message, not sample data and not an empty table.
""", ["src/data/adapters/supabase.ts", "src/data/repository.ts", "src/hooks/useClubData.ts"]),

  ("P3_authentication_and_protected_routes.md", "Real sign-in, sign-up, password reset and protected routes", """
Goal: replace the authentication placeholders with real email + password accounts (Supabase Auth), keeping the existing sign-in page design.

Steps:
1. Create the three files below exactly as given.
2. Wrap the app in <AuthProvider> (from src/auth/AuthProvider.tsx), outside the router, in src/main.tsx or App.tsx.
3. /sign-in page (existing design): add two tabs or toggles, "Sign in" and "Create account".
   - Sign in: email + password -> auth.signIn(). On success go to safeNextPath(?next) (from src/auth/redirects.ts).
   - Create account: email + password + confirm password -> auth.signUp(email, password, next). Then show "Check your email to confirm your address" and a "Resend email" link (auth.resendConfirmation).
   - "Forgot password?" -> email field -> auth.requestPasswordReset(email). Always show "If an account exists, we've sent a reset link", whether or not the address has an account.
   - Show error.message from the thrown error under the form. Disable the button while a request is in flight.
   - Password hint text: "At least 10 characters, with upper case, lower case and a number."
4. New route /auth/callback (add it to src/router/config.tsx, inside the Layout). Its page shows a small "Signing you in..." card. When useAuth().status becomes:
   - 'signed_in' -> navigate (replace) to safeNextPath(?next)
   - 'password_recovery' -> navigate to /settings?reset=1
   - 'signed_out' or 'error' after 10 seconds -> "This link is invalid or has expired." plus a link to /sign-in
5. Protect routes in src/router/config.tsx:
   - /dashboard, /profile, /settings -> wrap the element in <RequireAuth loading={<the page's skeleton/>}>
   - Signed-out visitors are sent to /sign-in?next=<where they were>.
6. Header/nav: when signed in, show the player's display name (profile.player.display_name, or the email if there is no profile yet) with a menu: Dashboard, Profile, Settings, Sign out (auth.signOut()). When signed out, show "Sign in".
7. Dashboard: remove the hardcoded players[0]. Use the signed-in player (profile.player.id). If hasPlayerProfile is false, show a "Create your player profile" card linking to /profile.
8. Do NOT add Google, Apple, magic-link or anonymous sign-in. Email + password only.
""", ["src/auth/redirects.ts", "src/auth/AuthProvider.tsx", "src/auth/guards.tsx"]),

  ("P4_profile_registration_and_scores.md", "Player profile, session sign-up, invitations and score confirmation", """
Goal: make the existing player features real. Every change is saved through the functions in src/data/actions.ts. The UI never shows a change as saved until the call succeeds.

Steps:
1. Create the two files below exactly as given.
2. Use useAction(fn) (src/hooks/useAction.ts) for every button or form below: disable while pending, show error.message on failure, and show success only after it resolves.
3. /profile (existing design):
   - If there is no player profile yet (useAuth().hasPlayerProfile is false): a form with display name (required), nickname, home city, bio and "Show me in the player directory" -> createMyPlayerProfile(), then auth.refreshProfile().
   - Otherwise: an edit form for the same fields -> updateMyPlayerProfile(profile.player.id, changes), then auth.refreshProfile().
   - "Contact details (only you and club organizers can see these)": phone, emergency contact name and phone -> saveMyContactDetails().
4. /settings (existing design):
   - Email notifications toggles and "Show my stats publicly" -> saveMyPreferences().
   - Change password (new password + confirm) -> auth.updatePassword(). If the URL has ?reset=1 or auth.status is 'password_recovery', show only this form with the heading "Choose a new password".
   - Change email -> auth.requestEmailChange(newEmail). Then show "Confirm the change from the links sent to both your old and new address".
   - Sign out of all devices -> auth.signOut('global').
5. New route /join (public). It reads ?token=.
   - Signed out: "You've been invited to The Usual Dinks. Sign in or create an account with the email address the invitation was sent to." with a link to signInPath(current path + query) from src/auth/redirects.ts
   - Signed in without a player profile: send them to /profile?next= followed by encodeURIComponent(current path + query). After the profile is created, /profile goes to safeNextPath(?next).
   - Otherwise: a "Join the club" button -> acceptInvitation(token). On success go to /dashboard. On failure show error.message (expired, revoked, already used, or a different email).
6. Session detail RSVP (replace the local-state RSVP):
   - "I'm in" -> registerForSession(session.id). The result says registered or waitlisted with a position. Show "You're on the waitlist (#N)" when waitlisted.
   - "Can't make it" -> cancelRegistration(session.id).
   - Then reload the page data with retry() from useClubData().
7. Scores (on the dashboard and match pages):
   - A player in a match can enter the score -> submitScore(match.id, [{ s1, s2 }]). Validate one game to 11, win by 2, before sending; the database checks again.
   - A "Scores waiting for you" card on the dashboard lists matches where an opponent submitted a score. Buttons: Confirm -> confirmScore(submissionId); Dispute (requires a short reason) -> disputeScore(submissionId, reason).
   - Unconfirmed or disputed scores never appear in standings or stats (the database already enforces this).
""", ["src/data/actions.ts", "src/hooks/useAction.ts"]),

  ("P5_organizer_workspace_wiring.md", "Organizer workspace: connect to the backend", """
Goal: connect the organizer screens to the backend. If the separate organizer workspace assignment has already built these screens, keep their design and only wire their controls to the functions listed here. If it has not, build only what is listed, in the existing visual style.

Steps:
1. Create the file below exactly as given (src/data/actions.ts and src/hooks/useAction.ts already exist from the previous prompt).
2. Route /organizer (and any sub-routes), wrapped in <RequireOrganizer leagueId={league.id}> from src/auth/guards.tsx. Get the league once with getLeague(VITE_LEAGUE_SLUG). Show an "Organizer" link in the user menu only when leagueAccess(profile, league.id).canScore is true. This is only for showing screens; the database re-checks every action.
3. Sessions: create session -> createSession({ league_id, title, starts_at, ends_at, capacity, status: 'scheduled' }); cancel (reason required) -> cancelSession(id, reason).
4. Roster and attendance for a session: sessionRoster(sessionId) shows registered players, then the waitlist in order. Per player: attendance selector (present / late / no-show / excused) -> setAttendance(registrationId, value); remove (reason required) -> removeRegistration(registrationId, reason).
5. Matches: create a doubles match from four roster players -> createDoublesMatch(league.id, [a, b], [c, d], { sessionId, round }).
6. Disputes: list matches with disputed or pending scores. Resolve by entering the correct score with a reason -> recordScoreAsOrganizer(matchId, games, reason). Void (reason required) -> voidMatch(matchId, reason).
7. Members: add a placeholder player (someone without an account yet) -> addPlaceholderPlayer(league.id, name); deactivate or reactivate -> setMemberStatus(league.id, playerId, status, reason).
8. Invitations: listInvitations(league.id) shows email, type, created, expires, accepted or revoked. "Invite player" (email) -> inviteMember(league.id, email) returns a link. Show it with a Copy button and the text "Send this link to the player yourself. It works once and expires." No email is sent automatically yet. Revoke -> revokeInvitation(id).
   Staff invitations (inviteStaff) are visible only when leagueAccess(...).isOwner is true.
9. Scorekeepers (canScore without canManage) see only attendance and score entry. Hide the other controls for them.
10. Never show another club's data. If a call fails with error.kind 'unauthorized', show "You don't have permission for this." and nothing else.
""", ["src/data/queries.ts"]),
]

def build():
    out = {}
    for fname, title, body, files in PROMPTS:
        text = f"# Readdy prompt: {title}\n\n(The Usual Dinks · BD-TUD-003 · generated from Aoeauthority/usualdinks contract/frontend. Copy everything below this line into Readdy.)\n\n---\n\n{RULES}\n{body.strip()}\n\n{files_block(files)}"
        out[fname] = text
    return out

def main():
    check = "--check" in sys.argv
    prompts = build(); bad = 0
    for name, text in prompts.items():
        n = len(text)
        path = OUT / name
        if n >= LIMIT:
            print(f"FAIL {name}: {n} characters (limit {LIMIT})"); bad += 1
        if check:
            if not path.exists() or path.read_text() != text:
                print(f"FAIL {name}: stale, run python3 scripts/build-readdy-prompts.py"); bad += 1
            else:
                print(f"PASS {name}: {n} characters, matches contract/frontend")
        else:
            OUT.mkdir(parents=True, exist_ok=True); path.write_text(text); print(f"wrote {name}: {n} characters")
    if check: print(f"READDY PROMPTS: {len(prompts) * 2 - bad} passed, {bad} failed")
    sys.exit(1 if bad else 0)

main()
