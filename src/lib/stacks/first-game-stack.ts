import { useCallback, useState } from 'react';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { usePlayCredit } from './play-credit-stack';

/**
 * A new player's first game, free or half price (_launch_07; amounts in ACADEMIX_PLAN X.3). The server decides who and how
 * much; taking it adds ordinary play credit, which the join sheet already spends. Nothing shows while it is off.
 */
export type FirstGame = { status: 'First.ok'; kind: 'free' | 'half'; amount: number; days: number } | { status: 'First.phone_needed' } | { status: 'First.none' };

const KEY = 'first-game';
const SCOPE = 'secondary_flow';

export function useFirstGame(lang: string) {
  const [offer, demand, setOffer] = useDemandState<FirstGame | null>(null, { key: KEY, scope: SCOPE });
  const { reload: reloadCredit } = usePlayCredit(lang);
  const [claiming, setClaiming] = useState(false);

  const read = useCallback(() => {
    demand(async ({ set }) => {
      const { data, error } = await supabaseBrowser.rpc('first_game_offer');
      set(!error && (data?.status === 'First.ok' || data?.status === 'First.phone_needed') ? (data as FirstGame) : { status: 'First.none' });
    });
  }, [demand]);
  const load = useCallback(() => { StateStack.core.resetDemand(SCOPE, KEY); read(); }, [read]);

  /** Never stops the join: refused or unreachable, the join sheet simply shows the real price before anything is paid. */
  const claim = useCallback(async () => {
    setClaiming(true);
    try {
      const { error } = await supabaseBrowser.rpc('first_game_claim');
      if (!error) { setOffer({ status: 'First.none' }); reloadCredit(); }
    } finally { setClaiming(false); }
  }, [reloadCredit, setOffer]);

  return { offer, load, claim, claiming };
}
