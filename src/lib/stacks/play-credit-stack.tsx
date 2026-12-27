import { useCallback, useState } from 'react';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { supabaseBrowser } from '@/lib/supabase/client';

/**
 * Play credit (ACADEMIX_PLAN 5.4i, _wallet_01): one key, one shape, one hook. The total, the switch,
 * each live credit and the recent used or expired ones, from `play_credit_summary`. Read by the
 * Payment card, the Play credit page and the join sheet; read again after a join or a change.
 */

export type PlayCredit = {
  id: string; description: string | null; source: string | null;
  amount: number; remaining: number; expires: string | null; created_at: string; state?: 'used' | 'expired';
};
export type PlayCreditSummary = { balance: number; autoUse: boolean; nextExpiry: string | null; credits: PlayCredit[]; history: PlayCredit[] };

const KEY = 'play-credit';
const SCOPE = 'secondary_flow';

export function usePlayCredit(lang: string) {
  const [summary, demand, setSummary] = useDemandState<PlayCreditSummary | null>(null, { key: KEY, scope: SCOPE, deps: [lang] });
  const [failed, setFailed] = useState(false);
  const load = useCallback(() => {
    demand(async ({ set }) => {
      const { data, error } = await supabaseBrowser.rpc('play_credit_summary', { p_locale: lang });
      const bad = !!error || data?.status !== 'Credit.ok';
      setFailed(bad);
      if (bad) return;
      set({
        balance: Number(data.balance ?? 0), autoUse: data.auto_use !== false, nextExpiry: data.next_expiry ?? null,
        credits: (data.credits ?? []) as PlayCredit[], history: (data.history ?? []) as PlayCredit[],
      });
    });
  }, [demand, lang]);
  const reload = useCallback(() => { StateStack.core.resetDemand(SCOPE, KEY); load(); }, [load]);
  return { summary, failed, load, reload, setSummary };
}

/** What an entry of `price` takes from play credit and from the balance (the server decides; this shows it). */
export function entrySplit(price: number, summary: PlayCreditSummary | null) {
  const credit = summary?.autoUse ? Math.min(Math.floor(summary.balance), price) : 0;
  return { credit, balance: Math.max(price - credit, 0) };
}
