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
