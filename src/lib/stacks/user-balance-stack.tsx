import { useCallback } from 'react';
import { useDemandState } from '@academix-admin/state-stack';
import { UserBalanceModel } from '@/models/user-balance';
import { supabaseBrowser } from '@/lib/supabase/client';

export const useUserBalance = (lang: string) => {
  return useDemandState<UserBalanceModel | null>(
             null,
             {
               key: "userBalance",
               persist: true,
               scope: "secondary_flow",
               deps: [lang],
             }
           );
};

/** The balance and a re-read of it. A failed read keeps the balance shown (it never blanks to 0). */
export function useLiveBalance(lang: string) {
  const [balance, demand, set] = useUserBalance(lang);
  const read = useCallback(async (): Promise<UserBalanceModel | null> => {
    try {
      const { data, error } = await supabaseBrowser.rpc('get_user_balance', { p_locale: lang });
      return !error && data && !data.error ? new UserBalanceModel(data) : null;
    } catch {
      return null;
    }
  }, [lang]);
  const load = useCallback(() => {
    demand(async ({ set: put }) => {
      const next = await read();
      if (next) put(next);
    });
  }, [demand, read]);
  const reload = useCallback(async () => {
    const next = await read();
    if (next) set(next);
  }, [read, set]);
  return { balance, load, reload };
}
