// Runs one write (from data/actions.ts) and exposes its state to a button or form:
//   const save = useAction(updateMyPlayerProfile);
//   <button disabled={save.pending} onClick={() => save.run(id, patch)}>Save</button>
//   {save.error && <p role="alert">{save.error.message}</p>}
// The UI must show `error.message` on failure and must never show the change as done until
// run() resolves. Double clicks are ignored while a call is in flight.
import { useCallback, useRef, useState } from 'react';
import { ActionError, toActionError } from '@/data/actions';

export function useAction<A extends unknown[], R>(fn: (...args: A) => Promise<R>, label = 'do that') {
  const [state, setState] = useState<{ pending: boolean; error: ActionError | null; done: boolean }>({ pending: false, error: null, done: false });
  const inFlight = useRef(false);
  const run = useCallback(async (...args: A): Promise<R | undefined> => {
    if (inFlight.current) return undefined;
    inFlight.current = true;
    setState({ pending: true, error: null, done: false });
    try {
      const r = await fn(...args);
      setState({ pending: false, error: null, done: true });
      return r;
    } catch (e) {
      setState({ pending: false, error: toActionError(e, label), done: false });
      return undefined;
    } finally {
      inFlight.current = false;
    }
  }, [fn, label]);
  const reset = useCallback(() => setState({ pending: false, error: null, done: false }), []);
  return { ...state, run, reset };
}
