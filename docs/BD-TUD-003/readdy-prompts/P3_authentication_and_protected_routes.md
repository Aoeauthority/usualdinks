# Readdy prompt: Real sign-in, sign-up, password reset and protected routes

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

### File: `src/auth/redirects.ts`

```ts
// Auth redirect helpers. Every link Supabase Auth emails (confirm sign-up, reset password,
// confirm email change) returns to ONE route: /auth/callback. That exact URL must be on the
// project's Redirect URLs allow-list (docs/BD-TUD-003/02_AUTHENTICATION_CONFIGURATION.md §5).

export const AUTH_CALLBACK_PATH = '/auth/callback';

/** Absolute callback URL for the current origin, with an optional in-app destination. */
export function authCallbackUrl(next?: string, origin: string = window.location.origin): string {
  const url = new URL(AUTH_CALLBACK_PATH, origin);
  const safe = safeNextPath(next);
  if (safe !== '/') url.searchParams.set('next', safe);
  return url.toString();
}

/**
 * Only same-site relative paths are allowed as post-sign-in destinations. Anything else
 * (absolute URLs, protocol-relative //evil.example, backslashes, javascript:) becomes "/".
 * Prevents open redirects through ?next=.
 */
export function safeNextPath(next: string | null | undefined): string {
  if (!next) return '/';
  const n = next.trim();
  if (!n.startsWith('/') || n.startsWith('//') || n.includes('\\') || /^\/+[a-z]+:/i.test(n)) return '/';
  if (n.startsWith(AUTH_CALLBACK_PATH)) return '/';
  return n;
}

/** Path to the sign-in page that comes back to `here` afterwards. */
export function signInPath(here: string): string {
  const safe = safeNextPath(here);
  return safe === '/' ? '/sign-in' : `/sign-in?next=${encodeURIComponent(safe)}`;
}
```

### File: `src/auth/AuthProvider.tsx`

```tsx
// Authentication state for the whole app (BD-TUD-003). Wrap <RouterProvider> / <App> in
// <AuthProvider>. Pages read it with useAuth(). Readdy owns every page and component that
// renders this state; this file owns only the state and the calls to Supabase Auth.
//
// Rules this provider enforces:
// - Email + password only. No anonymous sign-in, no OAuth providers (Google is deferred).
// - Sign-up always requires email confirmation; the confirmation link returns to /auth/callback.
// - The database decides what a user may do. `profile` (get_my_profile) is for display and for
//   choosing which screens to show. It is never a security boundary.
// - In demo mode (VITE_DATA_SOURCE=demo, dev builds only) auth is disabled and status is 'signed_out'.
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import type { Session, User } from '@supabase/supabase-js';
import { getSupabase } from '@/lib/supabase';
import { resolveDataSource } from '@/data/dataSource';
import { DataError, toDataError } from '@/data/errors';
import { authCallbackUrl } from '@/auth/redirects';

/** Shape returned by public.get_my_profile() (migration 0009). */
export interface MyProfile {
  player: {
    id: string; slug: string; display_name: string; nickname: string | null; avatar_url: string | null;
    bio: string | null; home_city: string | null; self_rated_skill: number | null; dominant_hand: string | null;
    is_directory_visible: boolean; status: 'active' | 'inactive' | 'archived';
  } | null;
  private: { phone: string | null; emergency_contact_name: string | null; emergency_contact_phone: string | null } | null;
  preferences: {
    email_session_reminders: boolean; email_court_assignments: boolean; email_results_posted: boolean;
    email_score_requests: boolean; email_waitlist_updates: boolean; show_stats_publicly: boolean;
    preferred_format: 'singles' | 'doubles' | null;
  } | null;
  email_verified: boolean;
  is_platform_admin: boolean;
  league_roles: { league_id: string; role: 'owner' | 'admin' | 'scorekeeper' }[];
}

export type AuthStatus = 'loading' | 'signed_out' | 'signed_in' | 'password_recovery' | 'error';

export interface AuthState {
  status: AuthStatus;
  session: Session | null;
  user: User | null;
  profile: MyProfile | null;
  /** True once the user has a player profile (required before joining a league or registering). */
  hasPlayerProfile: boolean;
  error: DataError | null;
  signUp(email: string, password: string, next?: string): Promise<{ needsEmailConfirmation: boolean }>;
  signIn(email: string, password: string): Promise<void>;
  signOut(scope?: 'local' | 'global'): Promise<void>;
  requestPasswordReset(email: string): Promise<void>;
  /** Call from the password-recovery screen (status === 'password_recovery') or account settings. */
  updatePassword(newPassword: string): Promise<void>;
  /** Sends confirmation links to BOTH the old and the new address (Secure email change is ON). */
  requestEmailChange(newEmail: string): Promise<void>;
  resendConfirmation(email: string): Promise<void>;
  refreshProfile(): Promise<void>;
}

const AuthContext = createContext<AuthState | null>(null);

/** Maps Supabase Auth errors to user-facing messages without revealing whether an account exists. */
export function toAuthError(err: unknown): DataError {
  const e = (err ?? {}) as { code?: string; status?: number; message?: string };
  switch (e.code) {
    case 'invalid_credentials': return new DataError('unauthorized', 'Email or password is incorrect.', err);
    case 'email_not_confirmed': return new DataError('unauthorized', 'Please confirm your email address first. We can resend the link.', err);
    case 'weak_password': return new DataError('server', 'Choose a password of at least 10 characters with upper case, lower case and a number.', err);
    case 'over_email_send_rate_limit':
    case 'over_request_rate_limit': return new DataError('rate_limited', 'Too many attempts. Please wait a few minutes and try again.', err);
    case 'same_password': return new DataError('server', 'The new password must be different from the current one.', err);
    case 'signup_disabled': return new DataError('unauthorized', 'New sign-ups are currently closed.', err);
    default: return e.status === 429 ? new DataError('rate_limited', 'Too many attempts. Please wait a few minutes and try again.', err)
                                     : toDataError(err, 'your account');
  }
}

export function AuthProvider({ children }: { children: ReactNode }) {
  const demo = useMemo(() => { try { return resolveDataSource() === 'demo'; } catch { return false; } }, []);
  const [status, setStatus] = useState<AuthStatus>(demo ? 'signed_out' : 'loading');
  const [session, setSession] = useState<Session | null>(null);
  const [profile, setProfile] = useState<MyProfile | null>(null);
  const [error, setError] = useState<DataError | null>(null);
  const recovering = useRef(false);

  const loadProfile = useCallback(async () => {
    const { data, error: e } = await getSupabase().rpc('get_my_profile');
    if (e) throw toDataError(e, 'your profile');
    setProfile((data ?? null) as MyProfile | null);
  }, []);

  useEffect(() => {
    if (demo) return;
    let supabase;
    try { supabase = getSupabase(); } catch (e) { setError(toDataError(e, 'sign-in')); setStatus('error'); return; }
    let active = true;
    const apply = async (s: Session | null) => {
      if (!active) return;
      setSession(s);
      if (!s) { setProfile(null); setStatus(recovering.current ? 'password_recovery' : 'signed_out'); return; }
      try { await loadProfile(); setError(null); }
      catch (e) { setError(e as DataError); }
      if (active) setStatus(recovering.current ? 'password_recovery' : 'signed_in');
    };
    supabase.auth.getSession().then(({ data }) => apply(data.session), (e) => { setError(toAuthError(e)); setStatus('error'); });
    const { data: sub } = supabase.auth.onAuthStateChange((event, s) => {
      if (event === 'PASSWORD_RECOVERY') recovering.current = true;
      if (event === 'SIGNED_OUT') recovering.current = false;
      // Never await Supabase calls inside this callback (supabase-js deadlock); defer instead.
      setTimeout(() => { void apply(s); }, 0);
    });
    return () => { active = false; sub.subscription.unsubscribe(); };
  }, [demo, loadProfile]);

  const value = useMemo<AuthState>(() => {
    const auth = () => getSupabase().auth;
    const guard = () => { if (demo) throw new DataError('config', 'Sign-in is not available in demo mode.'); };
    return {
      status, session, user: session?.user ?? null, profile, error,
      hasPlayerProfile: !!profile?.player,
      async signUp(email, password, next) {
        guard();
        const { data, error: e } = await auth().signUp({ email: email.trim(), password, options: { emailRedirectTo: authCallbackUrl(next) } });
        if (e) throw toAuthError(e);
        return { needsEmailConfirmation: !data.session };
      },
      async signIn(email, password) {
        guard();
        const { error: e } = await auth().signInWithPassword({ email: email.trim(), password });
        if (e) throw toAuthError(e);
      },
      async signOut(scope = 'local') {
        guard();
        const { error: e } = await auth().signOut({ scope });
        if (e) throw toAuthError(e);
      },
      async requestPasswordReset(email) {
        guard();
        const { error: e } = await auth().resetPasswordForEmail(email.trim(), { redirectTo: authCallbackUrl('/settings') });
        // Same response whether or not the address has an account (no account enumeration).
        if (e && e.status === 429) throw toAuthError(e);
      },
      async updatePassword(newPassword) {
        guard();
        const { error: e } = await auth().updateUser({ password: newPassword });
        if (e) throw toAuthError(e);
        recovering.current = false;
        setStatus('signed_in');
      },
      async requestEmailChange(newEmail) {
        guard();
        const { error: e } = await auth().updateUser({ email: newEmail.trim() }, { emailRedirectTo: authCallbackUrl('/settings') });
        if (e) throw toAuthError(e);
      },
      async resendConfirmation(email) {
        guard();
        const { error: e } = await auth().resend({ type: 'signup', email: email.trim(), options: { emailRedirectTo: authCallbackUrl() } });
        if (e && e.status === 429) throw toAuthError(e);
      },
      async refreshProfile() { guard(); await loadProfile(); },
    };
  }, [status, session, profile, error, demo, loadProfile]);

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}

export function useAuth(): AuthState {
  const ctx = useContext(AuthContext);
  if (!ctx) throw new Error('useAuth() must be used inside <AuthProvider>.');
  return ctx;
}
```

### File: `src/auth/guards.tsx`

```tsx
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
```
