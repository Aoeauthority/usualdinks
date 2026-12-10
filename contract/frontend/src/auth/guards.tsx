// Route guards (BD-TUD-003). These decide which SCREEN to show. They are not security:
// every read and write is re-checked by RLS, column grants and the RPCs in the database, so a
// user who bypasses a guard still gets nothing they are not allowed to have.
//
// Usage in src/router/config.tsx (Readdy-owned):
//   { path: 'dashboard', element: <RequireAuth><DashboardPage /></RequireAuth> }
//   { path: 'organizer/*', element: <RequireOrganizer><OrganizerWorkspace /></RequireOrganizer> }
import type { ReactNode } from 'react';
import { Navigate, useLocation } from 'react-router-dom';
import { useAuth, type MyProfile } from '@/auth/AuthProvider';
import { signInPath } from '@/auth/redirects';

export type OrganizerRole = 'owner' | 'admin' | 'scorekeeper';
const RANK: Record<OrganizerRole, number> = { scorekeeper: 1, admin: 2, owner: 3 };

/** What the signed-in user may do in a league, for choosing screens. The database re-checks everything. */
export function leagueAccess(profile: MyProfile | null, leagueId: string | null) {
  const role = (leagueId && profile?.league_roles.find((r) => r.league_id === leagueId)?.role) || null;
  const platform = !!profile?.is_platform_admin;
  const at = (min: OrganizerRole) => platform || (!!role && RANK[role] >= RANK[min]);
  return {
    role,
    isPlatformAdmin: platform,
    canScore: at('scorekeeper'),          // enter/correct scores, set attendance
    canManage: at('admin'),               // sessions, matches, members, invitations
    isOwner: platform || role === 'owner' // staff invitations with admin role
  };
}

interface GuardProps { children: ReactNode; loading?: ReactNode }

/** Signed-in users only. Signed-out visitors go to /sign-in and come back afterwards. */
export function RequireAuth({ children, loading = null }: GuardProps) {
  const { status } = useAuth();
  const location = useLocation();
  if (status === 'loading') return <>{loading}</>;
  if (status === 'password_recovery') return <Navigate to="/settings?reset=1" replace />;
  if (status !== 'signed_in') return <Navigate to={signInPath(location.pathname + location.search)} replace />;
  return <>{children}</>;
}

/** Signed in AND email confirmed (unconfirmed users cannot sign in with a password, but a
 *  session can outlive an email change). Shows `unverified` instead of the page. */
export function RequireVerified({ children, loading = null, unverified = null }: GuardProps & { unverified?: ReactNode }) {
  const { profile } = useAuth();
  return (
    <RequireAuth loading={loading}>
      {profile && !profile.email_verified ? <>{unverified}</> : <>{children}</>}
    </RequireAuth>
  );
}

/**
 * Organizer screens. Needs a staff role in `leagueId` (or platform admin) at `min` level.
 * Without one the user sees `forbidden` (default: redirect to the dashboard), never the screen.
 */
export function RequireOrganizer({ children, leagueId, min = 'scorekeeper', loading = null, forbidden }:
  GuardProps & { leagueId: string | null; min?: OrganizerRole; forbidden?: ReactNode }) {
  const { profile, status } = useAuth();
  const allowed = status === 'signed_in' && leagueAccess(profile, leagueId)[min === 'scorekeeper' ? 'canScore' : min === 'admin' ? 'canManage' : 'isOwner'];
  return (
    <RequireAuth loading={loading}>
      {status === 'signed_in' && !profile ? <>{loading}</> : allowed ? <>{children}</> : <>{forbidden ?? <Navigate to="/dashboard" replace />}</>}
    </RequireAuth>
  );
}
