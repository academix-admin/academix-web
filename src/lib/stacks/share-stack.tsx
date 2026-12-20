import { useCallback, useEffect } from 'react';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { shareService, type Outcome, type ShareBoard, type ShareQuiz, type MyShareQuiz } from '@/lib/share/share-service';
import type { DraftQuiz } from '@/lib/share/share-rules';

/**
 * The share loop's fetched data (ACADEMIX_PLAN Part VIII §10): a quiz by its link code, its board, and
 * the maker's own quizzes. Not persisted: a shared quiz is read fresh on open and kept live by the
 * Realtime broadcast (onBoardChange), never polled. A reload keeps what is shown until the answer comes.
 *
 * `reload` resets the key's demand first: `demand()` runs a loader once per key, so handing out the
 * plain loader as "reload" would do nothing on the second call (USAGE_PATTERN, state-stack).
 */
export type Loaded<T> = { data: T | null; error: string | null; loading: boolean };
const empty = <T,>(): Loaded<T> => ({ data: null, error: null, loading: true });

function useLoaded<T>(key: string, scope: string, enabled: boolean, read: () => Promise<Outcome<T>>) {
  const [state, demand, set] = useDemandState<Loaded<T>>(empty<T>(), { key, scope, persist: false, deps: [key] });

  const load = useCallback(() => {
    if (!enabled) return;
    demand(async ({ get, set: put }) => {
      put({ ...get(), loading: true });
      const r = await read();
      put(r.ok ? { data: r.data, error: null, loading: false } : { data: get().data, error: r.error, loading: false });
    });
  }, [enabled, demand, read]);

  useEffect(() => { load(); }, [load]);

  const reload = useCallback(() => {
    StateStack.core.resetDemand(scope, key);
    load();
  }, [scope, key, load]);

  return { state, reload, set };
}

export function useShareQuiz(code: string) {
  const read = useCallback(() => shareService.getQuiz(code), [code]);
  const { state, reload } = useLoaded<ShareQuiz>(`share-quiz:${code}`, 'share_flow', true, read);
  return { quiz: state, reload };
}

export function useShareBoard(code: string, limit = 20) {
  const read = useCallback(() => shareService.leaderboard(code, limit), [code, limit]);
  const { state, reload } = useLoaded<ShareBoard>(`share-board:${code}:${limit}`, 'share_flow', true, read);
  return { board: state, reload };
}

export function useMyShareQuizzes(usersId: string | null | undefined) {
  const read = useCallback(() => shareService.myQuizzes(), []);
  const { state, reload } = useLoaded<MyShareQuiz[]>(`share-mine:${usersId ?? 'none'}`, 'secondary_flow', Boolean(usersId), read);
  return { mine: state, reload };
}

/**
 * The quiz being made, kept on this device until it is published (persisted, in the signed-in flow's
 * scope, so sign-out clears it). The maker edits it; the preview plays it.
 */
export function useShareDraft(usersId: string | null | undefined, initial: DraftQuiz) {
  const [draft, , setDraft] = useDemandState<DraftQuiz>(initial, {
    key: `share-draft:${usersId ?? 'none'}`,
    scope: 'secondary_flow',
    deps: [usersId],
  });
  return { draft, setDraft };
}
