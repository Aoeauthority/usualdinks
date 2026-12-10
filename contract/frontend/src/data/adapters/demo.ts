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
