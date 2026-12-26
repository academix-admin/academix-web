import { useCallback, useEffect } from 'react';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { keepHeld } from '@/lib/stacks/effects';

/**
 * The advertiser's dashboard (_ads_01 ad_dashboard): one key, one shape, one hook, read by My adverts and the Advertise
 * page (its adverts are the database copy an edit opens from). Reloaded on resume and after every change.
 */

export type MyAdvert = {
  campaign_id: string; title: string; body: string | null; advertiser: string; image_url: string | null; link_url: string | null;
  cta: string | null; category: AdCategory; placement: string; pricing: 'view' | 'tap'; bid: number; min_age: number; max_age: number | null;
  countries: string[] | null; languages: string[] | null; status: 'live' | 'paused' | 'ended' | 'draft';
  review_status: 'waiting' | 'approved' | 'rejected'; review_note: string | null; spent: number; created_at: string;
  views: number; completed: number; taps: number; people: number;
};
export type AdCategory = 'game' | 'app' | 'website' | 'socials' | 'product' | 'event';
export type AdRecord = { created_at: string; kind: 'fund' | 'spend' | 'return'; amount: number; note: string | null; balance_after: number };
export type AdDashboard = {
  wallet: number; account: { balance: number; funded_total: number; spent_total: number; returned_total: number };
  min_fund: number; min_bid_view: number; min_bid_tap: number; adverts: MyAdvert[]; record: AdRecord[];
};
type Loaded = AdDashboard | 'failed' | null;
export const AD_KEY = 'ad-dashboard';
const SCOPE = 'secondary_flow';

export function useAdDashboard() {
  const { userData } = useUserData();
  const [state, demand] = useDemandState<Loaded>(null, { key: AD_KEY, scope: SCOPE });
  const load = useCallback(() => {
    demand(async ({ get, set }) => {
      const { data, error } = await supabaseBrowser.rpc('ad_dashboard');
      if (error || data?.status !== 'Ads.ok') { set(keepHeld(get())); return; }
      set({
        wallet: Number(data.wallet ?? 0), account: data.account, min_fund: Number(data.min_fund ?? 500),
        min_bid_view: Number(data.min_bid_view ?? 10), min_bid_tap: Number(data.min_bid_tap ?? 20),
        adverts: (data.adverts ?? []) as MyAdvert[], record: (data.record ?? []) as AdRecord[],
      });
    });
  }, [demand]);
  const reload = useCallback(() => { StateStack.core.resetDemand(SCOPE, AD_KEY); load(); }, [load]);
  useEffect(() => { if (userData) load(); }, [userData, load]);
  return { state, reload, data: state && typeof state === 'object' ? state : null };
}

/** An amount of coins in words (amounts here are coins, not naira: 1 NGN buys about 0.71 coins). */
export const naira = (v: number, lang: string) => `${Math.round(Number(v) || 0).toLocaleString(lang)} ${lang.startsWith('fr') ? 'pièces' : 'coins'}`;
export const amount = (v: number, lang: string) => Math.round(Number(v) || 0).toLocaleString(lang);
