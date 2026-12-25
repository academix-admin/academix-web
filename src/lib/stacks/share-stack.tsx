import { useCallback, useEffect } from 'react';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { shareService, type Outcome, type ShareBoard, type ShareComments, type ShareReplies, type ShareQuiz, type MyShareQuiz } from '@/lib/share/share-service';
import type { DraftQuiz } from '@/lib/share/share-rules';

/**
 * The share loop's fetched data (ACADEMIX_PLAN Part VIII §10): a quiz by its link code, its board, and
 * the maker's own quizzes. Not persisted: a shared quiz is read fresh on open and kept live by the
 * Realtime broadcast (joinQuizChannel), never polled. A reload keeps what is shown until the answer comes.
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

/** A quiz's comments, newest first; "Show more" appends the next page (cursor: the last one's time and id). */
export function useShareComments(code: string) {
  const read = useCallback(() => shareService.comments(code), [code]);
  const { state, reload, set } = useLoaded<ShareComments>(`share-comments:${code}`, 'share_flow', true, read);
  const loadMore = useCallback(async () => {
    const current = state.data;
    if (!current?.more || current.rows.length === 0) return;
    const last = current.rows[current.rows.length - 1];
    const r = await shareService.comments(code, { at: last.created_at, id: last.id });
    if (!r.ok) return;
    set((prev) => ({
      ...prev,
      data: prev.data ? { ...r.data, rows: [...prev.data.rows, ...r.data.rows.filter((c) => !prev.data!.rows.some((p) => p.id === c.id))] } : r.data,
    }));
  }, [code, state.data, set]);
  return { comments: state, reload, loadMore };
}

/** One comment's replies, oldest first, loaded when its thread is opened; "View more replies" appends. */
export function useShareReplies(commentId: string, enabled: boolean) {
  const read = useCallback(() => shareService.replies(commentId), [commentId]);
  const { state, reload, set } = useLoaded<ShareReplies>(`share-replies:${commentId}`, 'share_flow', enabled, read);
  const loadMore = useCallback(async () => {
    const current = state.data;
    if (!current?.more || current.rows.length === 0) return;
    const last = current.rows[current.rows.length - 1];
    const r = await shareService.replies(commentId, { at: last.created_at, id: last.id });
    if (!r.ok) return;
    set((prev) => ({
      ...prev,
      data: prev.data ? { ...r.data, rows: [...prev.data.rows, ...r.data.rows.filter((c) => !prev.data!.rows.some((p) => p.id === c.id))] } : r.data,
    }));
  }, [commentId, state.data, set]);
  return { replies: state, reload, loadMore };
}

/**
 * Who brought this device here: the maker of a shared quiz it opened without an account. Sign-up's
 * "Who invited you?" (step 6) starts with that person filled in, removable; Remove is remembered so it
 * does not come back. Kept for a day on this device, outside the sign-up scope (which is cleared when
 * sign-up is left, and a Google sign-up leaves and comes back).
 */
export type ShareInvite = { username: string; names: string; title: string; dismissed: boolean };
export function useShareInvite() {
  const [invite, , setInvite] = useDemandState<ShareInvite | null>(null, {
    key: 'share-invite',
    scope: 'invite_flow',
    ttl: 86400,
    revalidateOnMount: false,
  });
  return { invite, setInvite };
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
export function useShareDraft(usersId: string | null | undefined, initial: DraftQuiz, kind: 'share' | 'feed' = 'share') {
  const [draft, , setDraft] = useDemandState<DraftQuiz>(initial, {
    key: `${kind}-draft:${usersId ?? 'none'}`,
    scope: 'secondary_flow',
    deps: [usersId, kind],
  });
  return { draft, setDraft };
}
