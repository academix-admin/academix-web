import { useCallback, useEffect } from 'react';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { friendsService, type FriendPage, type FriendTab } from '@/lib/friends/friends-service';

/**
 * The Friends lists (two-way friends, _friends_01), one key per tab and account, in the signed-in
 * flow's scope (sign-out clears it). Kept between visits so the section opens on what it showed last,
 * then re-read; a reload keeps what is shown until the answer comes. "Show more" appends the next page.
 * No polling: the section re-reads when it comes back to the front and after every action.
 */
export type FriendsState = { data: FriendPage | null; error: string | null; loading: boolean };
const EMPTY: FriendsState = { data: null, error: null, loading: true };

export function useFriends(tab: FriendTab, usersId: string | null | undefined) {
  const key = `friends:${usersId ?? 'none'}:${tab}`;
  const scope = 'secondary_flow';
  const [state, demand, set] = useDemandState<FriendsState>(EMPTY, { key, scope, deps: [key] });

  const load = useCallback(() => {
    if (!usersId) return;
    demand(async ({ get, set: put }) => {
      put({ ...get(), loading: true });
      const r = await friendsService.list(tab);
      put(r.ok ? { data: r.data, error: null, loading: false } : { data: get().data, error: r.error, loading: false });
    });
  }, [usersId, tab, demand]);

  useEffect(() => { load(); }, [load]);

  const reload = useCallback(() => {
    StateStack.core.resetDemand(scope, key);
    load();
  }, [key, load]);

  const loadMore = useCallback(async () => {
    const cur = state.data;
    if (!cur?.more || cur.rows.length === 0) return;
    const last = cur.rows[cur.rows.length - 1];
    const r = await friendsService.list(tab, { at: last.at, id: last.users_id });
    if (!r.ok) return;
    set((prev) => ({
      ...prev,
      data: prev.data
        ? { ...r.data, rows: [...prev.data.rows, ...r.data.rows.filter((f) => !prev.data!.rows.some((p) => p.users_id === f.users_id))] }
        : r.data,
    }));
  }, [tab, state.data, set]);

  return { friends: state, reload, loadMore };
}
