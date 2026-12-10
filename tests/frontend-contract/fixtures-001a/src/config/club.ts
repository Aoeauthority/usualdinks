// Centralized club branding & behavior. Swap this per club for multi-club use.
export interface StandingsRules {
  minGames: number;
  primary: 'winPct';
  tiebreaker: 'avgDiff' | 'diff' | 'none';
}

export const CLUB = {
  name: 'The Usual Dinks',
  fullName: 'The Usual Dinks Pickleball Club',
  tagline: 'Same suspects. Different partners.',
  region: 'Central Florida',
  domain: 'https://theusualdinks.com',
  currentSeason: '2026',
  // Set to false to remove all demonstration data from the app.
  demoMode: true,
  // Player profile indexing disabled until privacy preferences exist.
  publicProfilesIndexable: false,
  // Provisional rules — official standings rules TBD by the club.
  standings: { minGames: 3, primary: 'winPct', tiebreaker: 'avgDiff' } as StandingsRules,
  // Spotlight awards stay locked until this many sessions are recorded.
  spotlightMinSessions: 4,
  phrases: {
    standings: 'Most Wanted',
    players: 'The Usual Suspects',
    profile: 'The Record',
    schedule: 'Court Dates',
    matches: 'Case Files',
    live: 'Court is in session.',
  },
  publicSitemapRoutes: ['/', '/schedule', '/players', '/standings', '/stats', '/matches', '/about'],
};

export const PRIMARY_NAV = [
  { to: '/', label: 'Home' },
  { to: '/schedule', label: 'Schedule' },
  { to: '/players', label: 'Players' },
  { to: '/standings', label: 'Standings' },
  { to: '/stats', label: 'Stats' },
  { to: '/matches', label: 'Match History' },
  { to: '/about', label: 'About' },
];

export const ACCOUNT_NAV = [
  { to: '/dashboard', label: 'My Dashboard', icon: 'ri-dashboard-line' },
  { to: '/profile', label: 'My Profile', icon: 'ri-user-line' },
  { to: '/settings', label: 'Settings', icon: 'ri-settings-3-line' },
];