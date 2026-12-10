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
