# 06 · Readdy Implementation Prompts

BD-TUD-003 · December 10, 2026 · Claude Code

Five copy-ready prompts. **Paste each file's text into Readdy, one at a time, in order**, and check Readdy's
preview after each before sending the next. Every prompt is under 18,000 characters.

| # | Prompt | File | Characters |
|---|---|---|---|
| P1 | Connect to the Supabase development backend: data layer (part 1 of 2) | [`readdy-prompts/P1_data_layer_part_1.md`](readdy-prompts/P1_data_layer_part_1.md) | 8,702 |
| P2 | Connect to the Supabase development backend: adapter and page states (part 2 of 2) | [`readdy-prompts/P2_data_layer_part_2_and_page_states.md`](readdy-prompts/P2_data_layer_part_2_and_page_states.md) | 15,192 |
| P3 | Real sign-in, sign-up, password reset and protected routes | [`readdy-prompts/P3_authentication_and_protected_routes.md`](readdy-prompts/P3_authentication_and_protected_routes.md) | 17,338 |
| P4 | Player profile, session sign-up, invitations and score confirmation | [`readdy-prompts/P4_profile_registration_and_scores.md`](readdy-prompts/P4_profile_registration_and_scores.md) | 17,544 |
| P5 | Organizer workspace: connect to the backend | [`readdy-prompts/P5_organizer_workspace_wiring.md`](readdy-prompts/P5_organizer_workspace_wiring.md) | 7,807 |

## How these prompts are made
- `scripts/build-readdy-prompts.py` generates them from `contract/frontend/`, so the code inside each prompt is
  byte-for-byte the code CI type-checks and tests. Never edit a prompt file by hand. Change the contract file and
  re-run the script.
- CI runs `--check`. It fails if a prompt is stale or reaches 18,000 characters.

## Before sending P1
- `usual-dinks-dev` exists, `deploy-dev` and `seed-dev` have passed, and Shawn has the project URL and the
  **publishable** key (Project Settings → API Keys) ready for Readdy's environment settings.
- Readdy's current version is backed up. The hourly `frontend-snapshot` workflow does this once the frontend
  repository and read token are configured. Otherwise, save a Readdy version first.

## After each prompt: acceptance checks
| After | Check |
|---|---|
| P1 | The app builds and every page looks exactly as before (the new files are not used yet) |
| P2 | Signed out, `/standings` shows the members-only message (not sample data, not an empty table). Network off → "We can't reach the server" + Try again |
| P3 | Create an account with your own email → confirmation email → link opens `/auth/callback` → signed in. `/dashboard` while signed out → `/sign-in?next=%2Fdashboard` |
| P4 | Create a player profile. As an organizer, create an invitation for your own address and open the link → you join the club. RSVP shows registered or waitlisted. Score entry and confirmation work with two accounts |
| P5 | The organizer link appears only for staff. A scorekeeper sees attendance and scores only. Every destructive action asks for a reason |

## Safety reminders (also inside every prompt)
- Don't add packages. Don't use Readdy's own Supabase or database features.
- No secret, service_role key or connection string in the frontend.
- No demo data when a request fails.
- Keep `noindex, nofollow`.
- Never connect Readdy's GitHub Push to `Aoeauthority/usualdinks`.
