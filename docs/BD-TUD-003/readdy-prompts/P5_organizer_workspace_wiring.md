# Readdy prompt: Organizer workspace: connect to the backend

(The Usual Dinks · BD-TUD-003 · generated from Aoeauthority/usualdinks contract/frontend. Copy everything below this line into Readdy.)

---

Ground rules (apply to this whole prompt):
- Keep the approved design exactly: same layout, colours, typography, navigation and copy unless this prompt names a change.
- Create the files below EXACTLY as given, character for character. Do not rewrite, reformat, "improve" or regenerate them. If something does not compile, stop and report the error instead of changing the file.
- Do not add npm packages. Do not use Readdy's Supabase/database features to create tables, policies, functions or storage.
- Never put a secret key, service_role key or database connection string anywhere in the frontend. Only VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY are allowed.
- Never show demo/sample data when a request fails. Show the error state described here instead.
- Keep <meta name="robots" content="noindex, nofollow"> in index.html.
- Never connect Readdy's GitHub Push to the Aoeauthority/usualdinks repository.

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

### File: `src/data/queries.ts`

```ts
// Reads for signed-in screens (dashboard, session detail, organizer workspace) that the public
// club snapshot (getClubData) does not cover. Only granted columns are selected; RLS decides
// which rows come back, so an organizer of another club simply gets no rows.
import { getSupabase } from '@/lib/supabase';
import { resolveDataSource } from '@/data/dataSource';
import { toActionError, ActionError } from '@/data/actions';

function db() {
  if (resolveDataSource() === 'demo') throw new ActionError('config', 'Signed-in data is not available in demo mode.');
  return getSupabase();
}

export interface PendingScore {
  submission_id: string; match_id: string; games: { s1: number; s2: number }[]; submitted_side: 1 | 2;
  created_at: string; status: 'pending' | 'disputed';
}
/** Score submissions on matches the caller played in that are still open (to confirm or dispute). */
export async function myOpenScoreSubmissions(): Promise<PendingScore[]> {
  const { data, error } = await db().from('score_submissions')
    .select('id, match_id, games, submitted_side, created_at, status').in('status', ['pending', 'disputed']).order('created_at', { ascending: false });
  if (error) throw toActionError(error, 'load scores waiting for you');
  return (data ?? []).map((r) => ({ submission_id: r.id, match_id: r.match_id, games: r.games, submitted_side: r.submitted_side, created_at: r.created_at, status: r.status }));
}

export interface RosterRow {
  registration_id: string; player_id: string; display_name: string; slug: string;
  status: 'registered' | 'waitlisted' | 'declined' | 'cancelled' | 'removed'; waitlist_position: number | null;
  attendance: 'unknown' | 'present' | 'late' | 'no_show' | 'excused'; registered_at: string;
}
/** Session roster with waitlist order. Members see it for their club; organizers use it to take attendance. */
export async function sessionRoster(sessionId: string): Promise<RosterRow[]> {
  const { data, error } = await db().from('session_registrations')
    .select('id, player_id, status, waitlist_position, attendance, registered_at, player:players(display_name, slug)')
    .eq('session_id', sessionId).order('registered_at');
  if (error) throw toActionError(error, 'load the session roster');
  type Row = { id: string; player_id: string; status: RosterRow['status']; waitlist_position: number | null; attendance: RosterRow['attendance'];
    registered_at: string; player: { display_name: string; slug: string } | { display_name: string; slug: string }[] | null };
  return ((data ?? []) as unknown as Row[]).map((r) => {
    const p = Array.isArray(r.player) ? r.player[0] : r.player;
    return { registration_id: r.id, player_id: r.player_id, display_name: p?.display_name ?? 'Private player', slug: p?.slug ?? '',
      status: r.status, waitlist_position: r.waitlist_position, attendance: r.attendance, registered_at: r.registered_at };
  });
}

export interface InvitationRow { id: string; email: string; invite_type: 'member' | 'admin'; role: string | null;
  created_at: string; expires_at: string; accepted_at: string | null; revoked_at: string | null }
/** Organizer view of invitations (the token itself is never readable). */
export async function listInvitations(leagueId: string): Promise<InvitationRow[]> {
  const { data, error } = await db().from('admin_invitations')
    .select('id, email, invite_type, role, created_at, expires_at, accepted_at, revoked_at').eq('league_id', leagueId).order('created_at', { ascending: false });
  if (error) throw toActionError(error, 'load invitations');
  return (data ?? []) as InvitationRow[];
}

export interface NotificationRow { id: string; type: string; title: string; body: string | null; link_path: string | null; created_at: string; read_at: string | null }
export async function myNotifications(limit = 20): Promise<NotificationRow[]> {
  const { data, error } = await db().from('notifications')
    .select('id, type, title, body, link_path, created_at, read_at').order('created_at', { ascending: false }).limit(limit);
  if (error) throw toActionError(error, 'load notifications');
  return (data ?? []) as NotificationRow[];
}
```
