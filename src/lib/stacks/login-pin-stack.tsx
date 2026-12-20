import { useCallback, useEffect } from 'react';
import { useDemandState } from '@academix-admin/state-stack';
import { supabaseBrowser } from '@/lib/supabase/client';

/**
 * Whether the signed-in account has a PIN (`has_login_pin`, which answers for auth.uid() only; the
 * PIN row itself is not readable by the client). null until known, or when the check failed: the
 * prompt only acts on a definite false. Not persisted, so a reload asks again.
 */
export function useHasLoginPin(usersId: string | null | undefined) {
  const [hasPin, demand, set] = useDemandState<boolean | null>(null, {
    key: `has-login-pin:${usersId ?? 'none'}`,
    scope: 'secondary_flow',
    persist: false,
    deps: [usersId],
  });

  const load = useCallback(() => {
    if (!usersId) return;
    demand(async ({ set: put }) => {
      const { data, error } = await supabaseBrowser.rpc('has_login_pin');
      if (error) {
        console.error('has_login_pin', error);
        return;
      }
      put(data === true);
    });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [usersId]);

  useEffect(() => { load(); }, [load]);

  return { hasPin, recheck: load, markSet: () => set(true) };
}
