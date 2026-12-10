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
