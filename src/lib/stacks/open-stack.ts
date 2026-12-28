import { useCallback, useEffect, useState } from 'react';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { ALL_OPEN, readOpen, type Open } from '@/lib/open/open-rules';
import { publicList } from '@/lib/public-lists';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useUserData } from './user-stack';

const SCOPE = 'secondary_flow';

/**
 * What is open for the person looking (ACADEMIX_PLAN XII.5): their own answer signed in, everybody's answer for a visitor. One key each, kept
 * on the phone, so the next visit is right from the first paint. Asked again after five minutes at most: a page mounts several of these.
 */
export function useOpen(): Open & { tellMe: (on: boolean) => Promise<void>; saving: boolean; reload: () => void } {
  const { userData } = useUserData(), me = userData?.usersId, key = `open:${me ?? 'visitor'}`;
  const [held, demand, set] = useDemandState<Open>(ALL_OPEN, { key, scope: SCOPE, persist: true, revalidateOnMount: false, ttl: 300_000, deps: [key] });
  const [saving, setSaving] = useState(false);
  const read = useCallback(() => {
    void demand(async ({ set: put }) => {
      const { data, error } = me ? await supabaseBrowser.rpc('what_is_open') : await publicList<unknown>('open');
      const got = error ? null : readOpen(data);
      if (got) put(got);
    });
  }, [demand, me]);
  useEffect(read, [read]);
  const reload = useCallback(() => { StateStack.core.resetDemand(SCOPE, key); read(); }, [key, read]);
  const open = held ?? ALL_OPEN;
  /** Shown at once; put back if the server did not take it. */
  const tellMe = useCallback(async (on: boolean) => {
    setSaving(true); set({ ...open, told: on });
    const { data, error } = await supabaseBrowser.rpc('open_tell_me', { p_on: on });
    if (error || data?.status !== 'Open.ok') set({ ...open, told: !on });
    setSaving(false);
  }, [open, set]);
  return { ...open, tellMe, saving, reload };
}
