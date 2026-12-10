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
