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
