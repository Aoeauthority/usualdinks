# Readdy prompt: Connect to the Supabase development backend: adapter and page states (part 2 of 2)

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

Goal: finish the data connection from part 1 and give every data-driven page a loading and an error state.

Steps:
1. Create `src/data/adapters/supabase.ts`, and replace `src/data/repository.ts` and `src/hooks/useClubData.ts`, with exactly the content below.
2. The new `useClubData()` keeps every field pages already use and adds `status` ('loading' | 'ready' | 'error'), `error` and `retry()`. On every page that calls it (home, schedule, session detail, players, player profile, standings, stats, matches, dashboard):
   - Loading: while status === 'loading', show a skeleton in place of each data section, in the existing card style. Not the empty-state text.
   - Error: when status === 'error', show one small panel in the page's existing style:
     * error.kind 'unauthorized' or 'not_found' -> "This club's pages are for members. Sign in with your invited account." with a link to /sign-in
     * 'network' -> "We can't reach the server right now." with a Try again button that calls retry()
     * 'rate_limited' -> "Too many requests. Please try again in a minute."
     * anything else -> "Something went wrong." with a Try again button
   - Empty: keep the existing empty states (status === 'ready' with no rows).
3. Demo banner: in src/components/feature/Layout.tsx (and anywhere else) replace CLUB.demoMode with isDemo from useClubData(). Then set demoMode: false in src/config/club.ts.
4. Standings ties: in src/lib/stats.ts computeStandings(), players with identical win %, average point differential and games played share a rank (1, 1, 3, ...), matching the database.

Check before finishing: signed out, /standings shows the members-only message, not sample data and not an empty table.

### File: `src/data/adapters/supabase.ts`

```ts
// Supabase adapter: reads the club's data through the REST Data API (RLS enforced) and maps it
// onto the 001A frontend view models (src/types/league.ts), so existing pages and the pure
// statistics in src/lib/stats.ts keep working unchanged.
//
// Contract: docs/BD-TUD-002/09_FRONTEND_DATA_CONTRACT.md
// - Read-only. All writes go through RPCs (documented separately), never direct table writes.
// - Errors are thrown as DataError. There is NO fallback to demonstration data.
import type { SupabaseClient } from '@supabase/supabase-js';
import type { ClubData, Match, MembershipStatus, Player, Session, SessionStatus } from '@/types/league';
import type { ClubRepository } from '@/data/repository';
import { DataError, toDataError } from '@/data/errors';

export interface SupabaseAdapterOptions {
  leagueSlug: string;
}

// ---- row shapes returned by the selects below (only granted columns are requested) ----
interface LeagueRow { id: string; name: string; timezone: string; standings_min_games: number }
interface MemberRow {
  status: 'active' | 'inactive' | 'archived';
  member_type: 'member' | 'guest';
  joined_at: string;
  player: { id: string; slug: string; display_name: string; nickname: string | null; avatar_url: string | null } | null;
}
interface SessionRow {
  id: string; title: string; starts_at: string; start_time_tbd: boolean; planned_rounds: number | null;
  play_style: string | null; status: 'scheduled' | 'in_progress' | 'completed' | 'cancelled' | 'draft';
  season: { name: string } | null; venue: { name: string } | null;
  session_courts: { court_id: string }[];
  session_registrations: { player_id: string; status: string }[];
}
interface MatchRow {
  id: string; session_id: string | null; round_number: number | null;
  status: 'scheduled' | 'awaiting_confirmation' | 'disputed' | 'final' | 'void';
  court: { label: string } | null;
  match_participants: { player_id: string; side: 1 | 2 }[];
  match_games: { game_number: number; side1_points: number; side2_points: number }[];
}

const SESSION_STATUS: Record<SessionRow['status'], SessionStatus | null> = {
  scheduled: 'upcoming', in_progress: 'live', completed: 'completed',
  cancelled: null,   // not representable in the 001A model yet; omitted (see contract §6)
  draft: null,       // never visible to non-staff (RLS); omitted defensively
};
const PLAY_STYLE_LABEL: Record<string, string> = {
  rotating_partners: 'Rotating partners · doubles',
  fixed_partners: 'Fixed partners · doubles',
  round_robin: 'Round robin · doubles',
  open_play: 'Open play',
};

export function initialsOf(name: string): string {
  const parts = name.trim().split(/\s+/).filter(Boolean);
  const first = parts[0]?.[0] ?? '';
  const last = parts.length > 1 ? parts[parts.length - 1][0] : (parts[0]?.[1] ?? '');
  return (first + last).toUpperCase();
}

/** YYYY-MM-DD and HH:mm of an instant in the league's time zone. */
export function localParts(iso: string, timeZone: string): { date: string; time: string } {
  const fmt = new Intl.DateTimeFormat('en-CA', {
    timeZone, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hourCycle: 'h23',
  });
  const p = Object.fromEntries(fmt.formatToParts(new Date(iso)).map((x) => [x.type, x.value]));
  return { date: `${p.year}-${p.month}-${p.day}`, time: `${p.hour}:${p.minute}` };
}

export function mapPlayer(row: MemberRow): Player | null {
  if (!row.player || row.status === 'archived') return null;
  const status: MembershipStatus = row.member_type === 'guest' ? 'guest' : row.status === 'active' ? 'active' : 'inactive';
  return {
    id: row.player.id,
    slug: row.player.slug,
    name: row.player.display_name,
    nickname: row.player.nickname,
    initials: initialsOf(row.player.display_name),
    status,
    memberSince: row.joined_at.slice(0, 10),
    skillRating: null,                       // ratings are deferred (migration 0008 not applied)
    photoUrl: row.player.avatar_url,
  };
}

export function mapSession(row: SessionRow, timeZone: string): Session | null {
  const status = SESSION_STATUS[row.status];
  if (!status) return null;
  const { date, time } = localParts(row.starts_at, timeZone);
  return {
    id: row.id,
    date,
    startTime: row.start_time_tbd ? null : time,
    location: row.venue?.name ?? null,
    courts: row.session_courts.length || null,
    rounds: row.planned_rounds,
    format: PLAY_STYLE_LABEL[row.play_style ?? 'rotating_partners'] ?? row.play_style ?? 'Doubles',
    status,
    season: row.season?.name ?? '',
    confirmedPlayerIds: row.session_registrations.filter((r) => r.status === 'registered').map((r) => r.player_id),
  };
}

export function mapMatch(row: MatchRow): Match | null {
  if (row.status === 'void' || !row.session_id) return null;
  const side = (n: 1 | 2) => row.match_participants.filter((p) => p.side === n).map((p) => p.player_id).sort();
  const games = [...row.match_games].sort((a, b) => a.game_number - b.game_number);
  const isFinal = row.status === 'final';
  // MVP format is ONE game to 11, win by 2. If a league later plays multiple games, the
  // 001A single-score model receives total points; winner logic should then move server-side.
  const scoreA = isFinal ? games.reduce((s, g) => s + g.side1_points, 0) : 0;
  const scoreB = isFinal ? games.reduce((s, g) => s + g.side2_points, 0) : 0;
  const courtNo = Number((row.court?.label ?? '').match(/\d+/)?.[0] ?? 0);
  return {
    id: row.id,
    sessionId: row.session_id,
    round: row.round_number ?? 0,
    court: courtNo,
    teamA: side(1),
    teamB: side(2),
    scoreA,
    scoreB,
    status: isFinal ? 'final' : row.status === 'scheduled' ? 'scheduled' : 'in_progress',
  };
}

export function createSupabaseRepository(supabase: SupabaseClient, opts: SupabaseAdapterOptions): ClubRepository {
  return {
    async getClubData(signal?: AbortSignal): Promise<ClubData> {
      // Row types are declared above; supabase-js cannot infer to-one embeds without generated types.
      const q = <T>(p: PromiseLike<{ data: unknown; error: unknown }>, what: string) =>
        Promise.resolve(p).then(({ data, error }) => {
          if (error) throw toDataError(error, what);
          return data as T;
        }, (e: unknown) => { throw toDataError(e, what); });

      const withSignal = <B extends { abortSignal: (s: AbortSignal) => B }>(b: B) => (signal ? b.abortSignal(signal) : b);

      const league = await q<LeagueRow | null>(
        withSignal(supabase.from('leagues').select('id, name, timezone, standings_min_games').eq('slug', opts.leagueSlug)).maybeSingle(),
        'the club');
      if (!league) {
        // Members-only leagues are invisible to signed-out visitors and non-members, so this
        // is "not found OR not allowed". Pages show the sign-in / no-access state, never demo data.
        throw new DataError('not_found', 'This club is not visible to you. Sign in with an invited account.');
      }

      const [members, sessions, matches] = await Promise.all([
        q<MemberRow[]>(withSignal(supabase.from('league_members')
          .select('status, member_type, joined_at, player:players(id, slug, display_name, nickname, avatar_url)')
          .eq('league_id', league.id)), 'players'),
        q<SessionRow[]>(withSignal(supabase.from('play_sessions')
          .select('id, title, starts_at, start_time_tbd, planned_rounds, play_style, status, season:seasons(name), venue:venues(name), session_courts(court_id), session_registrations(player_id, status)')
          .eq('league_id', league.id).order('starts_at', { ascending: true })), 'sessions'),
        q<MatchRow[]>(withSignal(supabase.from('matches')
          .select('id, session_id, round_number, status, court:courts(label), match_participants(player_id, side), match_games(game_number, side1_points, side2_points)')
          .eq('league_id', league.id)), 'matches'),
      ]);

      return {
        players: members.map(mapPlayer).filter((p): p is Player => p !== null).sort((a, b) => a.name.localeCompare(b.name)),
        sessions: sessions.map((s) => mapSession(s, league.timezone)).filter((s): s is Session => s !== null),
        matches: matches.map(mapMatch).filter((m): m is Match => m !== null)
          .sort((a, b) => a.sessionId.localeCompare(b.sessionId) || a.round - b.round || a.court - b.court),
        isDemo: false,
      };
    },
  };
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
