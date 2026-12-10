// DEMONSTRATION DATA ONLY — fictional placeholder players, not real club members.
// Remove by setting CLUB.demoMode = false (src/config/club.ts) or deleting this file.
import type { Match, Player, Session } from '@/types/league';

export const demoPlayers: Player[] = [
  { id: 'p1', slug: 'player-alpha', name: 'Player Alpha', nickname: 'Demo', initials: 'PA', status: 'active', memberSince: '2026-01-10', skillRating: null, photoUrl: null },
  { id: 'p2', slug: 'player-bravo', name: 'Player Bravo', nickname: null, initials: 'PB', status: 'active', memberSince: '2026-01-10', skillRating: null, photoUrl: null },
  { id: 'p3', slug: 'player-charlie', name: 'Player Charlie', nickname: null, initials: 'PC', status: 'active', memberSince: '2026-02-07', skillRating: null, photoUrl: null },
  { id: 'p4', slug: 'player-delta', name: 'Player Delta', nickname: null, initials: 'PD', status: 'active', memberSince: '2026-02-07', skillRating: null, photoUrl: null },
  { id: 'p5', slug: 'player-echo', name: 'Player Echo', nickname: null, initials: 'PE', status: 'active', memberSince: '2026-03-14', skillRating: null, photoUrl: null },
  { id: 'p6', slug: 'player-foxtrot', name: 'Player Foxtrot', nickname: null, initials: 'PF', status: 'active', memberSince: '2026-03-14', skillRating: null, photoUrl: null },
  { id: 'p7', slug: 'player-golf', name: 'Player Golf', nickname: null, initials: 'PG', status: 'active', memberSince: '2026-04-04', skillRating: null, photoUrl: null },
  { id: 'p8', slug: 'player-hotel', name: 'Player Hotel', nickname: null, initials: 'PH', status: 'active', memberSince: '2026-04-04', skillRating: null, photoUrl: null },
  { id: 'p9', slug: 'player-india', name: 'Player India', nickname: null, initials: 'PI', status: 'inactive', memberSince: '2026-05-02', skillRating: null, photoUrl: null },
];

const all8 = ['p1', 'p2', 'p3', 'p4', 'p5', 'p6', 'p7', 'p8'];

export const demoSessions: Session[] = [
  { id: 'demo-s1', date: '2026-11-14', startTime: null, location: null, courts: 2, rounds: 3, format: 'Rotating partners · doubles', status: 'completed', season: '2026', confirmedPlayerIds: all8 },
  { id: 'demo-s2', date: '2026-11-21', startTime: null, location: null, courts: 2, rounds: 3, format: 'Rotating partners · doubles', status: 'completed', season: '2026', confirmedPlayerIds: all8 },
  { id: 'demo-s3', date: '2026-12-05', startTime: null, location: null, courts: 2, rounds: 3, format: 'Rotating partners · doubles', status: 'completed', season: '2026', confirmedPlayerIds: all8 },
  { id: 'demo-s4', date: '2026-12-12', startTime: null, location: null, courts: null, rounds: null, format: 'Rotating partners · doubles', status: 'upcoming', season: '2026', confirmedPlayerIds: ['p1', 'p2', 'p3', 'p5', 'p6', 'p7', 'p8'] },
];

export const demoMatches: Match[] = [
  { id: 'm1', sessionId: 'demo-s1', round: 1, court: 1, teamA: ['p1', 'p2'], teamB: ['p3', 'p4'], scoreA: 11, scoreB: 7, status: 'final' },
  { id: 'm2', sessionId: 'demo-s1', round: 1, court: 2, teamA: ['p5', 'p6'], teamB: ['p7', 'p8'], scoreA: 9, scoreB: 11, status: 'final' },
  { id: 'm3', sessionId: 'demo-s1', round: 2, court: 1, teamA: ['p1', 'p3'], teamB: ['p5', 'p7'], scoreA: 11, scoreB: 5, status: 'final' },
  { id: 'm4', sessionId: 'demo-s1', round: 2, court: 2, teamA: ['p2', 'p4'], teamB: ['p6', 'p8'], scoreA: 11, scoreB: 9, status: 'final' },
  { id: 'm5', sessionId: 'demo-s1', round: 3, court: 1, teamA: ['p1', 'p4'], teamB: ['p6', 'p7'], scoreA: 8, scoreB: 11, status: 'final' },
  { id: 'm6', sessionId: 'demo-s1', round: 3, court: 2, teamA: ['p2', 'p3'], teamB: ['p5', 'p8'], scoreA: 11, scoreB: 6, status: 'final' },
  { id: 'm7', sessionId: 'demo-s2', round: 1, court: 1, teamA: ['p1', 'p5'], teamB: ['p2', 'p6'], scoreA: 11, scoreB: 4, status: 'final' },
  { id: 'm8', sessionId: 'demo-s2', round: 1, court: 2, teamA: ['p3', 'p7'], teamB: ['p4', 'p8'], scoreA: 11, scoreB: 8, status: 'final' },
  { id: 'm9', sessionId: 'demo-s2', round: 2, court: 1, teamA: ['p1', 'p6'], teamB: ['p3', 'p8'], scoreA: 7, scoreB: 11, status: 'final' },
  { id: 'm10', sessionId: 'demo-s2', round: 2, court: 2, teamA: ['p2', 'p7'], teamB: ['p4', 'p5'], scoreA: 11, scoreB: 9, status: 'final' },
  { id: 'm11', sessionId: 'demo-s2', round: 3, court: 1, teamA: ['p1', 'p7'], teamB: ['p2', 'p8'], scoreA: 11, scoreB: 3, status: 'final' },
  { id: 'm12', sessionId: 'demo-s2', round: 3, court: 2, teamA: ['p3', 'p5'], teamB: ['p4', 'p6'], scoreA: 10, scoreB: 12, status: 'final' },
  { id: 'm13', sessionId: 'demo-s3', round: 1, court: 1, teamA: ['p1', 'p8'], teamB: ['p4', 'p7'], scoreA: 11, scoreB: 9, status: 'final' },
  { id: 'm14', sessionId: 'demo-s3', round: 1, court: 2, teamA: ['p2', 'p5'], teamB: ['p3', 'p6'], scoreA: 6, scoreB: 11, status: 'final' },
  { id: 'm15', sessionId: 'demo-s3', round: 2, court: 1, teamA: ['p1', 'p2'], teamB: ['p5', 'p6'], scoreA: 11, scoreB: 8, status: 'final' },
  { id: 'm16', sessionId: 'demo-s3', round: 2, court: 2, teamA: ['p3', 'p4'], teamB: ['p7', 'p8'], scoreA: 11, scoreB: 7, status: 'final' },
  { id: 'm17', sessionId: 'demo-s3', round: 3, court: 1, teamA: ['p1', 'p3'], teamB: ['p6', 'p8'], scoreA: 9, scoreB: 11, status: 'final' },
  { id: 'm18', sessionId: 'demo-s3', round: 3, court: 2, teamA: ['p2', 'p4'], teamB: ['p5', 'p7'], scoreA: 11, scoreB: 5, status: 'final' },
];