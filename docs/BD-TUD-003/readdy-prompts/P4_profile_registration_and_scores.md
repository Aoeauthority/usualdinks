# Readdy prompt: Player profile, session sign-up, invitations and score confirmation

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

### File: `src/data/actions.ts`

```ts
// Write operations (BD-TUD-003). Every write goes through a database RPC or a column-granted
// table write that RLS re-checks. Nothing here grants anything; it only asks the database.
// Every function rejects with ActionError (a DataError with a user-facing message) and never
// pretends to succeed. There is no demo-mode fallback: in demo mode writes are refused.
import type { SupabaseClient } from '@supabase/supabase-js';
import { getSupabase } from '@/lib/supabase';
import { resolveDataSource } from '@/data/dataSource';
import { DataError, toDataError } from '@/data/errors';

export class ActionError extends DataError {}

interface PgError { code?: string; message?: string; details?: string; hint?: string; status?: number }

/** Maps database errors from the RPCs (migrations 0006 + 0009) to messages a player can act on. */
export function toActionError(err: unknown, action: string): ActionError {
  if (err instanceof ActionError) return err;
  const e = (err ?? {}) as PgError;
  switch (e.code) {
    case '42501': return new ActionError('unauthorized', `You don't have permission to ${action}.`, err);
    case '28000': return new ActionError('unauthorized', 'Please confirm your email address before making changes.', err);
    case 'P0429': return new ActionError('rate_limited', 'Too many requests. Please wait a while and try again.', err);
    case 'P0002': return new ActionError('not_found', `We couldn't find that. It may have been removed.`, err);
    // P0001 / 22023 / 23514 carry a short, safe, human-readable message written in the RPC.
    case 'P0001': case '22023': case '23514':
      return new ActionError('server', e.message ? e.message.charAt(0).toUpperCase() + e.message.slice(1) : `Could not ${action}.`, err);
    case '23505': return new ActionError('server', 'That already exists. Try a different value.', err);
    default: {
      const d = toDataError(err, action);
      return new ActionError(d.kind, d.kind === 'server' ? `Something went wrong while trying to ${action}.` : d.message, err);
    }
  }
}

function db(): SupabaseClient {
  let mode;
  try { mode = resolveDataSource(); } catch (e) { throw new ActionError('config', (e as Error).message, e); }
  if (mode === 'demo') throw new ActionError('config', 'Changes are disabled in demo mode.');
  return getSupabase();
}

async function rpc<T>(fn: string, args: Record<string, unknown>, action: string): Promise<T> {
  const { data, error } = await db().rpc(fn, args);
  if (error) throw toActionError(error, action);
  return data as T;
}

const newKey = () => crypto.randomUUID();

// ------------------------------------------------------------------ league lookup
export interface LeagueRef { id: string; slug: string; name: string; timezone: string }
export async function getLeague(slug: string): Promise<LeagueRef> {
  const { data, error } = await db().from('leagues').select('id, slug, name, timezone').eq('slug', slug).maybeSingle();
  if (error) throw toActionError(error, 'load the club');
  if (!data) throw new ActionError('not_found', 'This club is private or does not exist. Sign in with an invited account to see it.');
  return data as LeagueRef;
}

// ------------------------------------------------------------------ player: own profile
export interface PlayerProfileInput {
  display_name: string; nickname?: string | null; bio?: string | null; home_city?: string | null;
  self_rated_skill?: number | null; dominant_hand?: 'right' | 'left' | 'ambidextrous' | null; is_directory_visible?: boolean;
}
/** Turns a display name into the URL slug format the database accepts (^[a-z0-9]+(-[a-z0-9]+)*$). */
export function slugify(name: string): string {
  return name.normalize('NFKD').replace(/[̀-ͯ]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 50) || 'player';
}
/** First step after confirming email: creates the caller's own player profile (owner forced by the DB). */
export async function createMyPlayerProfile(input: PlayerProfileInput): Promise<string> {
  const base = slugify(input.display_name);
  for (let i = 0; i < 5; i++) {
    const slug = i === 0 ? base : `${base}-${Math.random().toString(36).slice(2, 6)}`;
    const { data, error } = await db().from('players').insert({ ...input, slug }).select('id').single();
    if (!error) return (data as { id: string }).id;
    if (error.code !== '23505') throw toActionError(error, 'create your profile');
  }
  throw new ActionError('server', 'Could not find a free profile address. Try a slightly different name.');
}
export async function updateMyPlayerProfile(playerId: string, patch: Partial<PlayerProfileInput>): Promise<void> {
  const { data, error } = await db().from('players').update(patch).eq('id', playerId).select('id');
  if (error) throw toActionError(error, 'update your profile');
  if (!data?.length) throw new ActionError('unauthorized', "You can only edit your own profile.");
}
export async function saveMyContactDetails(playerId: string, v: { phone?: string | null; emergency_contact_name?: string | null; emergency_contact_phone?: string | null }): Promise<void> {
  const { error } = await db().from('player_private').upsert({ player_id: playerId, ...v }, { onConflict: 'player_id' });
  if (error) throw toActionError(error, 'save your contact details');
}
export async function saveMyPreferences(playerId: string, v: {
  email_session_reminders?: boolean; email_court_assignments?: boolean; email_results_posted?: boolean;
  email_score_requests?: boolean; email_waitlist_updates?: boolean; show_stats_publicly?: boolean; preferred_format?: 'singles' | 'doubles' | null;
}): Promise<void> {
  const { error } = await db().from('player_preferences').upsert({ player_id: playerId, ...v }, { onConflict: 'player_id' });
  if (error) throw toActionError(error, 'save your preferences');
}

// ------------------------------------------------------------------ player: membership and sessions
/** Accepts an invitation link token (member or staff). Requires a confirmed email that matches the invitation. */
export const acceptInvitation = (token: string) => rpc<string>('accept_invitation', { p_token: token }, 'accept this invitation');
export interface RegistrationResult { reg_status: 'registered' | 'waitlisted'; reg_waitlist_position: number | null }
export async function registerForSession(sessionId: string): Promise<RegistrationResult> {
  const rows = await rpc<RegistrationResult[]>('register_for_session', { p_session_id: sessionId }, 'sign up for this session');
  return rows[0];
}
export const cancelRegistration = (sessionId: string) => rpc<void>('cancel_session_registration', { p_session_id: sessionId }, 'cancel your spot');

// ------------------------------------------------------------------ player: scores
export type Games = { s1: number; s2: number }[];
/** Submits a score for a match you played in. Opponents must confirm before it counts. */
export const submitScore = (matchId: string, games: Games, idempotencyKey: string = newKey()) =>
  rpc<string>('submit_match_score', { p_match_id: matchId, p_games: games, p_idempotency_key: idempotencyKey }, 'submit this score');
export const confirmScore = (submissionId: string) =>
  rpc<string>('respond_to_score_submission', { p_submission_id: submissionId, p_decision: 'confirm' }, 'confirm this score');
export const disputeScore = (submissionId: string, reason: string) =>
  rpc<string>('respond_to_score_submission', { p_submission_id: submissionId, p_decision: 'dispute', p_reason: reason }, 'dispute this score');
export const markNotificationRead = async (id: string) => {
  const { error } = await db().from('notifications').update({ read_at: new Date().toISOString() }).eq('id', id);
  if (error) throw toActionError(error, 'update this notification');
};

// ------------------------------------------------------------------ organizer (league staff)
// The database requires the matching league role for each call; see leagueAccess() in auth/guards.tsx.
export interface NewSession { league_id: string; title: string; starts_at: string; ends_at: string; capacity?: number | null;
  season_id?: string | null; venue_id?: string | null; planned_rounds?: number | null; start_time_tbd?: boolean; status?: 'draft' | 'scheduled' }
export async function createSession(s: NewSession): Promise<string> {
  const { data, error } = await db().from('play_sessions').insert(s).select('id').single();
  if (error) throw toActionError(error, 'create this session');
  return (data as { id: string }).id;
}
export const cancelSession = (sessionId: string, reason: string) => rpc<void>('admin_cancel_session', { p_session_id: sessionId, p_reason: reason }, 'cancel this session');
export const setAttendance = (registrationId: string, attendance: 'unknown' | 'present' | 'late' | 'no_show' | 'excused') =>
  rpc<void>('admin_set_attendance', { p_registration_id: registrationId, p_attendance: attendance }, 'record attendance');
export const removeRegistration = (registrationId: string, reason: string) =>
  rpc<void>('admin_remove_registration', { p_registration_id: registrationId, p_reason: reason }, 'remove this player from the session');
export const createDoublesMatch = (leagueId: string, side1: [string, string], side2: [string, string],
  opts: { sessionId?: string; seasonId?: string; courtId?: string; round?: number } = {}) =>
  rpc<string>('admin_create_match', { p_league_id: leagueId, p_format: 'doubles', p_side1: side1, p_side2: side2,
    p_session_id: opts.sessionId ?? null, p_season_id: opts.seasonId ?? null, p_court_id: opts.courtId ?? null,
    p_round: opts.round ?? null, p_division_id: null, p_scheduled_at: null }, 'create this match');
/** Organizer enters or corrects a score (resolves disputes). A reason is required for corrections. */
export const recordScoreAsOrganizer = (matchId: string, games: Games, reason: string, idempotencyKey: string = newKey()) =>
  rpc<string>('admin_record_match_score', { p_match_id: matchId, p_games: games, p_reason: reason, p_idempotency_key: idempotencyKey }, 'record this score');
export const voidMatch = (matchId: string, reason: string) => rpc<void>('admin_void_match', { p_match_id: matchId, p_reason: reason }, 'void this match');
export const addPlaceholderPlayer = (leagueId: string, displayName: string) =>
  rpc<string>('admin_create_player', { p_league_id: leagueId, p_display_name: displayName, p_slug: slugify(displayName) }, 'add this player');
export const setMemberStatus = (leagueId: string, playerId: string, status: 'active' | 'inactive' | 'archived', reason: string) =>
  rpc<void>('admin_set_league_member', { p_league_id: leagueId, p_player_id: playerId, p_status: status, p_reason: reason }, 'change this membership');

/**
 * Creates a member invitation and returns the link to share. No email is sent by the system yet
 * (transactional email is a later phase): the organizer copies the link to the invitee.
 * The token is shown once and is stored only as a hash.
 */
export async function inviteMember(leagueId: string, email: string, origin: string = window.location.origin): Promise<string> {
  const token = await rpc<string>('create_member_invitation', { p_league_id: leagueId, p_email: email.trim() }, 'invite this person');
  return `${origin}/join?token=${encodeURIComponent(token)}`;
}
export async function inviteStaff(leagueId: string, email: string, role: 'admin' | 'scorekeeper', origin: string = window.location.origin): Promise<string> {
  const token = await rpc<string>('create_admin_invitation', { p_league_id: leagueId, p_email: email.trim(), p_role: role }, 'invite this organizer');
  return `${origin}/join?token=${encodeURIComponent(token)}`;
}
export const revokeInvitation = (invitationId: string) => rpc<void>('revoke_invitation', { p_invitation_id: invitationId }, 'revoke this invitation');
```

### File: `src/hooks/useAction.ts`

```ts
// Runs one write (from data/actions.ts) and exposes its state to a button or form:
//   const save = useAction(updateMyPlayerProfile);
//   <button disabled={save.pending} onClick={() => save.run(id, patch)}>Save</button>
//   {save.error && <p role="alert">{save.error.message}</p>}
// The UI must show `error.message` on failure and must never show the change as done until
// run() resolves. Double clicks are ignored while a call is in flight.
import { useCallback, useRef, useState } from 'react';
import { ActionError, toActionError } from '@/data/actions';

export function useAction<A extends unknown[], R>(fn: (...args: A) => Promise<R>, label = 'do that') {
  const [state, setState] = useState<{ pending: boolean; error: ActionError | null; done: boolean }>({ pending: false, error: null, done: false });
  const inFlight = useRef(false);
  const run = useCallback(async (...args: A): Promise<R | undefined> => {
    if (inFlight.current) return undefined;
    inFlight.current = true;
    setState({ pending: true, error: null, done: false });
    try {
      const r = await fn(...args);
      setState({ pending: false, error: null, done: true });
      return r;
    } catch (e) {
      setState({ pending: false, error: toActionError(e, label), done: false });
      return undefined;
    } finally {
      inFlight.current = false;
    }
  }, [fn, label]);
  const reset = useCallback(() => setState({ pending: false, error: null, done: false }), []);
  return { ...state, run, reset };
}
```
