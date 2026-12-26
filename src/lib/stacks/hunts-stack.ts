'use client';

import { useCallback, useEffect } from 'react';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { supabaseBrowser } from '@/lib/supabase/client';

export type HuntCode = { hint: string; reward: number; found: boolean; left: number };
export type Hunt = { hunt_id: string; title: string; description: string | null; sponsor: string | null; ends_at: string | null; open: boolean;
  codes: HuntCode[] | null; found: number; total: number };
export type HuntsLoaded = { hunts: Hunt[] } | 'failed' | null;

const SCOPE = 'secondary_flow';
const KEY = 'hunts-list';

/**
 * The live hunts, one copy for Rewards (its count) and the Hunts page (the list). `reload` is what a page calls when it
 * is on top again. A read that fails keeps the hunts already shown.
 */
export function useHunts() {
  const [state, demand] = useDemandState<HuntsLoaded>(null, { key: KEY, scope: SCOPE });
  const load = useCallback(() => {
    demand(async ({ get, set }) => {
      const { data, error } = await supabaseBrowser.rpc('hunt_list');
      if (error || data?.status !== 'Hunt.ok') { const held = get(); if (!held || held === 'failed') set('failed'); return; }
      set({ hunts: (data.hunts ?? []) as Hunt[] });
    });
  }, [demand]);
  const reload = useCallback(() => { StateStack.core.resetDemand(SCOPE, KEY); load(); }, [load]);
  useEffect(() => { load(); }, [load]);
  return { state, hunts: state && typeof state === 'object' ? state.hunts : null, reload };
}
