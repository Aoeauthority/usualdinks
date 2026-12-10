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
