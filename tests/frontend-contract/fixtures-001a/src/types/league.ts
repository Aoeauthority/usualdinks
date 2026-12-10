// Frontend view models only. NOT a production database schema (see Prompt 001B).
export type MembershipStatus = 'active' | 'inactive' | 'guest';

export interface Player {
  id: string;
  slug: string;
  name: string;
  nickname: string | null;
  initials: string;
  status: MembershipStatus;
  memberSince: string;
  skillRating: number | null;
  photoUrl: string | null;
}

export type SessionStatus = 'upcoming' | 'live' | 'completed';

export interface Session {
  id: string;
  date: string;
  startTime: string | null;
  location: string | null;
  courts: number | null;
  rounds: number | null;
  format: string;
  status: SessionStatus;
  season: string;
  confirmedPlayerIds: string[];
}

export interface Match {
  id: string;
  sessionId: string;
  round: number;
  court: number;
  teamA: string[];
  teamB: string[];
  scoreA: number;
  scoreB: number;
  status: 'final' | 'scheduled' | 'in_progress';
}

export interface ClubData {
  players: Player[];
  sessions: Session[];
  matches: Match[];
  isDemo: boolean;
}