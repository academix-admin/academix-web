import { useCallback, useEffect } from 'react';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { collected, readGoals, type Goals } from '@/lib/goals/goal-rules';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useUserData } from './user-stack';

const SCOPE = 'secondary_flow';
type Held = { data: Goals; at: number } | 'failed' | null;

/**
 * Missions and medals, one copy for the Reward tab, Missions and Medals. Kept on the phone, so the next visit draws at once. `reload` is for a
 * page that is on top again; within half a minute it keeps what it has, or the day turning would be the only thing that changed.
 */
export function useGoals(lang: string) {
  const { userData } = useUserData(), me = userData?.usersId, key = `goals:${me ?? ''}:${lang}`;
  const [held, demand, set] = useDemandState<Held>(null, { key, scope: SCOPE, persist: true, deps: [key] });
  const load = useCallback(() => {
    if (!me) return;
    void demand(async ({ get, set: put }) => {
      const { data, error } = await supabaseBrowser.rpc('goals_mine', { p_locale: lang });
      const got = error ? null : readGoals(data);
      if (got) put({ data: got, at: Date.now() });
      else if (!get()) put('failed');
    });
  }, [demand, lang, me]);
  useEffect(load, [load]);
  const at = held && held !== 'failed' ? held.at : 0;
  const reload = useCallback(() => { if (Date.now() - at < 30_000) return; StateStack.core.resetDemand(SCOPE, key); load(); }, [at, key, load]);
  const retry = useCallback(() => { set(null); StateStack.core.resetDemand(SCOPE, key); load(); }, [key, load, set]);
  /** Shown at once; the server's sum is the last word, and a failure puts back what was there. True when it was taken. */
  const collect = useCallback(async (goal?: string) => {
    if (!held || held === 'failed') return false;
    const before = held, now = { ...held, data: collected(held.data, goal) };
    if (now.data === held.data) return false;
    set(now);
    const { data, error } = await supabaseBrowser.rpc('goal_collect', { p_key: goal ?? null });
    if (error || (data?.status !== 'Goals.ok' && data?.status !== 'Goals.nothing')) { set(before); return false; }
    set({ ...now, data: { ...now.data, stars: Number(data.stars) || now.data.stars } });
    return true;
  }, [held, set]);
  return { goals: held && held !== 'failed' ? held.data : null, failed: held === 'failed', reload, retry, collect };
}
