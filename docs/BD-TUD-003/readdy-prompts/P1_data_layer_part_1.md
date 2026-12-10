# Readdy prompt: Connect to the Supabase development backend: data layer (part 1 of 2)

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

Goal: replace the fictional data source with the real backend, without changing how any page looks.
This is part 1 of 2. Add these files now; part 2 adds the Supabase adapter and the page states.
Until part 2 is applied the app still builds in demo mode only (`npm run dev` with VITE_DATA_SOURCE=demo).

Steps:
1. Create or replace each file below with exactly the content given.
2. Create `.env.example` at the project root with exactly the content given.
3. In Readdy's environment settings for the PREVIEW, set these four values (all public; Shawn supplies the two Supabase values from the usual-dinks-dev project's API Keys page):
   VITE_SUPABASE_URL=https://<project-ref>.supabase.co
   VITE_SUPABASE_PUBLISHABLE_KEY=<publishable key, starts with sb_publishable_>
   VITE_LEAGUE_SLUG=usual-dinks
   VITE_DATA_SOURCE=supabase
4. Do not change any page yet.

### File: `.env.example`

```
# Public, browser-safe configuration for the Usual Dinks frontend. Copy to .env.local (never commit .env.local).
# The publishable key is safe to ship to browsers; RLS protects the data. NEVER add a secret / service_role key.
VITE_SUPABASE_URL=http://127.0.0.1:54321
VITE_SUPABASE_PUBLISHABLE_KEY=sb_publishable_replace_me
# Which league this site shows.
VITE_LEAGUE_SLUG=usual-dinks
# supabase (default) | demo. "demo" works only in a non-production Vite mode (npm run dev).
VITE_DATA_SOURCE=supabase
```

### File: `src/lib/supabase.ts`

```ts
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
```

### File: `src/data/errors.ts`

```ts
// Errors the data layer can surface to pages. Pages render an error state for every kind;
// none of them may be answered by showing demonstration data instead.
export type DataErrorKind =
  | 'config'        // missing/invalid public configuration (deployment problem)
  | 'network'       // request never reached the API (offline, DNS, CORS)
  | 'unauthorized'  // not signed in, session expired, or not allowed to see this league
  | 'not_found'     // league slug does not exist or is not visible to this user
  | 'rate_limited'  // too many requests; retry later
  | 'server';       // any other API/database error

export class DataError extends Error {
  readonly kind: DataErrorKind;
  readonly cause?: unknown;
  constructor(kind: DataErrorKind, message: string, cause?: unknown) {
    super(message);
    this.name = 'DataError';
    this.kind = kind;
    this.cause = cause;
  }
}

interface PostgrestLikeError { code?: string; message?: string; status?: number }

/** Maps a supabase-js / PostgREST error into a DataError. */
export function toDataError(err: unknown, context: string): DataError {
  if (err instanceof DataError) return err;
  const e = (err ?? {}) as PostgrestLikeError;
  const code = e.code ?? '';
  if (err instanceof TypeError || /fetch|network/i.test(e.message ?? '')) {
    return new DataError('network', `Could not reach the server while loading ${context}.`, err);
  }
  if (code === 'PGRST301' || code === 'PGRST302' || code === '42501' || code === '28000' || e.status === 401 || e.status === 403) {
    return new DataError('unauthorized', `You do not have access to ${context}.`, err);
  }
  if (code === 'P0429') return new DataError('rate_limited', 'Too many requests. Please wait a moment and try again.', err);
  return new DataError('server', `Something went wrong while loading ${context}.`, err);
}
```

### File: `src/data/dataSource.ts`

```ts
// Chooses the data source. Real data is the default everywhere.
// Demo data is a separate, explicit mode that a PRODUCTION build can never enable:
// it requires a non-production Vite mode AND VITE_DATA_SOURCE=demo.
export type DataSourceMode = 'supabase' | 'demo';

export function resolveDataSource(env: Record<string, string | boolean | undefined> = import.meta.env): DataSourceMode {
  const requested = String(env.VITE_DATA_SOURCE ?? 'supabase').trim().toLowerCase();
  const isProductionBuild = env.PROD === true || env.MODE === 'production';
  if (requested === 'demo') {
    if (isProductionBuild) {
      // Fail loudly rather than silently serving fictional data on a real site.
      throw new Error('Demo data cannot be enabled in a production build. Remove VITE_DATA_SOURCE=demo.');
    }
    return 'demo';
  }
  if (requested !== 'supabase') throw new Error(`Unknown VITE_DATA_SOURCE "${requested}".`);
  return 'supabase';
}

export function leagueSlug(env: Record<string, string | boolean | undefined> = import.meta.env): string {
  return String(env.VITE_LEAGUE_SLUG ?? 'usual-dinks').trim();
}
```

### File: `src/data/repository.ts`

```ts
// Data access layer. Replaces the synchronous getClubData() from Prompt 001A with an async
// repository. Pages keep using useClubData(); only its loading/error fields are new.
import type { ClubData } from '@/types/league';
import { resolveDataSource, leagueSlug } from '@/data/dataSource';
import { createDemoRepository } from '@/data/adapters/demo';
import { createSupabaseRepository } from '@/data/adapters/supabase';
import { getSupabase } from '@/lib/supabase';
import { DataError } from '@/data/errors';

export interface ClubRepository {
  /** Loads everything the public club pages need. Rejects with DataError; never falls back to demo data. */
  getClubData(signal?: AbortSignal): Promise<ClubData>;
}

let repo: ClubRepository | null = null;

export function getRepository(): ClubRepository {
  if (repo) return repo;
  let mode;
  try {
    mode = resolveDataSource();
  } catch (e) {
    throw new DataError('config', (e as Error).message, e);
  }
  if (mode === 'demo') {
    repo = createDemoRepository();
  } else {
    try {
      repo = createSupabaseRepository(getSupabase(), { leagueSlug: leagueSlug() });
    } catch (e) {
      throw new DataError('config', (e as Error).message, e);
    }
  }
  return repo;
}

/** Test seam: inject a repository (unit tests, storybook). */
export function setRepositoryForTests(r: ClubRepository | null): void {
  repo = r;
}
```

### File: `src/data/adapters/demo.ts`

```ts
// Explicit demo adapter. Only reachable when resolveDataSource() returns 'demo'
// (never in a production build). Data is clearly flagged isDemo: true.
import type { ClubRepository } from '@/data/repository';
import { demoMatches, demoPlayers, demoSessions } from '@/mocks/demoLeague';

export function createDemoRepository(): ClubRepository {
  return {
    async getClubData() {
      return { players: demoPlayers, sessions: demoSessions, matches: demoMatches, isDemo: true };
    },
  };
}
```

### File: `src/hooks/useClubData.ts`

```ts
// Drop-in replacement for the 001A hook. Same derived fields as before, plus:
//   status: 'loading' | 'ready' | 'error'   error: DataError | null   retry(): void
// While loading or on error the collections are EMPTY (never demo data); pages must render
// the loading / error states described in 09_FRONTEND_DATA_CONTRACT.md §5.
import { useCallback, useEffect, useMemo, useState } from 'react';
import { getRepository } from '@/data/repository';
import { DataError, toDataError } from '@/data/errors';
import type { ClubData, Player, Session } from '@/types/league';

export type ClubDataStatus = 'loading' | 'ready' | 'error';
const EMPTY: ClubData = { players: [], sessions: [], matches: [], isDemo: false };

export default function useClubData() {
  const [state, setState] = useState<{ status: ClubDataStatus; data: ClubData; error: DataError | null }>(
    { status: 'loading', data: EMPTY, error: null });
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    const ctrl = new AbortController();
    setState((s) => ({ ...s, status: 'loading', error: null }));
    let repo;
    try {
      repo = getRepository();
    } catch (e) {
      setState({ status: 'error', data: EMPTY, error: toDataError(e, 'the club') });
      return () => ctrl.abort();
    }
    repo.getClubData(ctrl.signal).then(
      (data) => { if (!ctrl.signal.aborted) setState({ status: 'ready', data, error: null }); },
      (e) => { if (!ctrl.signal.aborted) setState({ status: 'error', data: EMPTY, error: toDataError(e, 'the club') }); },
    );
    return () => ctrl.abort();
  }, [attempt]);

  const retry = useCallback(() => setAttempt((n) => n + 1), []);

  return useMemo(() => {
    const data = state.data;
    const playersById = new Map<string, Player>(data.players.map((p) => [p.id, p]));
    const sessionsById = new Map<string, Session>(data.sessions.map((s) => [s.id, s]));
    const sortedSessions = [...data.sessions].sort((a, b) => a.date.localeCompare(b.date));
    const upcoming = sortedSessions.filter((s) => s.status !== 'completed');
    const completed = sortedSessions.filter((s) => s.status === 'completed').reverse();
    return {
      ...data, playersById, sessionsById,
      nextSession: upcoming[0] ?? null, upcoming, completed, latestSession: completed[0] ?? null,
      status: state.status, error: state.error, retry,
    };
  }, [state, retry]);
}
```
