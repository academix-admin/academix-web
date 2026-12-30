import { useCallback, useEffect } from 'react';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import type { PhoneState } from '@/lib/phone/phone-rules';
import { keepHeld } from './effects';
import { useUserData } from './user-stack';

const SCOPE = 'secondary_flow';

/** Whether numbers must be proved, whether this one is, and a code already on its way (_phone_01). null until it has been read once. */
export function usePhoneState() {
  const { userData } = useUserData(), me = userData?.usersId, key = `phone-state:${me ?? ''}`;
  const [held, demand] = useDemandState<PhoneState | 'failed' | null>(null, { key, scope: SCOPE, persist: true, deps: [key] });
  const read = useCallback(() => {
    if (!me) return;
    void demand(async ({ get, set }) => {
      const { data, error } = await supabaseBrowser.rpc('phone_state');
      if (error || data?.status !== 'Phone.ok') { if (error) console.error('[phone]', error); set(keepHeld(get())); return; }
      set({ on: !!data.on, proved: !!data.proved, fixed: !!data.fixed, waiting: data.waiting ? { ...data.waiting, read_at: Date.now() } : null });
    });
  }, [demand, me]);
  useEffect(read, [read]);
  const reload = useCallback(() => { StateStack.core.resetDemand(SCOPE, key); read(); }, [key, read]);
  return { phone: held && held !== 'failed' ? held : null, failed: held === 'failed', reload };
}
