import { useCallback, useEffect } from 'react';
import { useDemandState } from '@academix-admin/state-stack';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { keepHeld, recheck } from '@/lib/stacks/effects';

/** A gift code you sponsor (_gift_01). `claims` of `max_claims` people took `unit` play credit each; what is left comes back when it ends. */
export type Gift = { gift_id: string; code: string; message: string | null; unit: number; max_claims: number; claims: number; min_age: number;
  my_country: boolean; expires_at: string; status: 'live' | 'ended'; returned: number; created_at: string };
type Gifts = { wallet: number; min_unit: number; max_claims: number; gifts: Gift[] };
const KEY = 'gift-codes';

/** The one read of your gifts and the wallet they are paid from. `effects.ts` patches it. */
export function useGifts() {
  const { userData } = useUserData();
  const [state, demand] = useDemandState<Gifts | 'failed' | null>(null, { key: KEY, scope: 'secondary_flow' });
  useEffect(() => {
    if (!userData) return;
    demand(async ({ get, set }) => {
      const { data, error } = await supabaseBrowser.rpc('gift_mine');
      if (error || data?.status !== 'Gift.ok') { set(keepHeld(get())); return; }
      set({ wallet: Number(data.wallet ?? 0), min_unit: Number(data.min_unit ?? 50), max_claims: Number(data.max_claims ?? 1000), gifts: (data.gifts ?? []) as Gift[] });
    });
  }, [userData, demand]);
  const reload = useCallback(() => recheck(KEY), []);
  return { data: state && typeof state === 'object' ? state : null, failed: state === 'failed', reload };
}
