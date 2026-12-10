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
