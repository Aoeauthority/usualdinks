// Supabase browser client. PUBLIC configuration only.
// The publishable (or legacy anon) key is designed to be public: every request it makes is
// limited by Row Level Security and column grants in the database. NEVER put a secret key
// (sb_secret_...) or a service_role JWT here or anywhere in the frontend.
import { createClient, type SupabaseClient } from '@supabase/supabase-js';

export class ConfigError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'ConfigError';
  }
}

/** Throws if a value looks like a privileged credential. Defence in depth; CI also scans the build. */
export function assertPublicKey(key: string): void {
  if (key.startsWith('sb_secret_')) throw new ConfigError('A Supabase SECRET key was supplied to the browser. Use the publishable key.');
  if (key.startsWith('eyJ')) {
    try {
      const payload = JSON.parse(atob(key.split('.')[1].replace(/-/g, '+').replace(/_/g, '/')));
      if (payload.role && payload.role !== 'anon') {
        throw new ConfigError(`A Supabase key with role "${payload.role}" was supplied to the browser. Use the publishable key.`);
      }
    } catch (e) {
      if (e instanceof ConfigError) throw e;
      throw new ConfigError('Supabase key is not a valid publishable key.');
    }
  }
}

export interface SupabasePublicConfig {
  url: string;
  publishableKey: string;
}

export function readSupabaseConfig(env: Record<string, string | boolean | undefined> = import.meta.env): SupabasePublicConfig {
  const url = String(env.VITE_SUPABASE_URL ?? '').trim();
  const publishableKey = String(env.VITE_SUPABASE_PUBLISHABLE_KEY ?? '').trim();
  if (!url || !publishableKey) {
    throw new ConfigError('Supabase is not configured: set VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY.');
  }
  if (!/^https:\/\//.test(url) && !/^http:\/\/(127\.0\.0\.1|localhost)(:\d+)?$/.test(url)) {
    throw new ConfigError('VITE_SUPABASE_URL must be https (or http://127.0.0.1 / localhost for local development).');
  }
  assertPublicKey(publishableKey);
  return { url, publishableKey };
}

let client: SupabaseClient | null = null;

/** Lazily created singleton, so demo mode never needs Supabase configuration. */
export function getSupabase(): SupabaseClient {
  if (!client) {
    const { url, publishableKey } = readSupabaseConfig();
    client = createClient(url, publishableKey, {
      auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true, flowType: 'pkce' },
    });
  }
  return client;
}
