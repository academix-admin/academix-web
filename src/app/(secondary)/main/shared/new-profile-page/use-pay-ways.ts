import { useCallback, useEffect } from 'react';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { ensureSession } from '@/utils/checkers';
import { PaginateModel } from '@/models/paginate-model';
import type { Bank, Wallet, Way } from './pay-account';

const SCOPE = 'secondary_flow', all = () => new PaginateModel().toJson();
export async function postJson<T>(url: string, body: unknown): Promise<T> {
  const jwt = await ensureSession();
  if (!jwt) throw new Error('no session');
  const res = await fetch(url, { method: 'POST', headers: { Authorization: `Bearer ${jwt}`, 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
  return res.json();
}
type Ways = { wallets: Wallet[]; walletId: string; ways: Way[] };

/** The currencies open to this person, theirs first, and the ways of one of them. Kept, and read again behind what is shown. */
export function usePayWays(buy: boolean, walletId: string | undefined) {
  const { lang } = useLanguage(), { userData } = useUserData();
  const country = userData?.countryTable?.countryId, key = `pay-ways:${buy ? 'in' : 'out'}:${walletId ?? ''}`;
  const [held, demand] = useDemandState<{ data: Ways | null; failed: boolean }>({ data: null, failed: false }, { key, scope: SCOPE, deps: [lang, country] });
  const load = useCallback(() => {
    if (!country) return;
    demand(async ({ get, set }) => {
      const [mine, others] = await Promise.all([
        supabaseBrowser.rpc(buy ? 'fetch_user_top_up_wallet' : 'fetch_user_withdraw_wallets', { p_locale: lang, p_country_id: country }),
        supabaseBrowser.rpc(buy ? 'fetch_top_up_wallets' : 'fetch_withdraw_wallets', { p_locale: lang, p_limit_by: 100, p_after_wallets: all() }),
      ]);
      const own = mine.data as Wallet | null, wallets = ((others.data ?? []) as Wallet[]).filter((w) => w.payment_wallet_id !== own?.payment_wallet_id);
      if (own?.payment_wallet_id) wallets.unshift(own);
      const at = walletId ?? wallets[0]?.payment_wallet_id;
      const { data, error } = at ? await supabaseBrowser.rpc(buy ? 'fetch_top_up_methods' : 'fetch_withdraw_methods', { p_locale: lang, p_limit_by: 100, p_wallet_id: at, p_after_methods: all() }) : { data: null, error: mine.error ?? others.error };
      const bad = !!error || (!at && !!(mine.error || others.error));
      set(bad ? { data: get().data, failed: true } : { data: { wallets, walletId: at ?? '', ways: (data ?? []) as Way[] }, failed: false });
    });
  }, [demand, buy, lang, country, walletId]);
  useEffect(() => { load(); }, [load]);
  const again = useCallback(() => { StateStack.core.resetDemand(SCOPE, key); load(); }, [key, load]);
  return { data: held.data, failed: held.failed, again };
}

/** Every bank one method pays to. */
export function useBanks(methodId: string | undefined, on: boolean) {
  const key = `pay-banks:${methodId ?? ''}`;
  const [held, demand] = useDemandState<{ banks: Bank[]; failed: boolean }>({ banks: [], failed: false }, { key, scope: SCOPE });
  const load = useCallback(() => {
    if (!on || !methodId) return;
    demand(async ({ get, set }) => {
      const r = await postJson<{ status: string; banks?: Bank[] }>('/api/banks', { methodId }).catch(() => null);
      set(r?.status === 'BankStatus.success' && r.banks?.length ? { banks: r.banks, failed: false } : { banks: get().banks, failed: true });
    });
  }, [demand, methodId, on]);
  useEffect(() => { load(); }, [load]);
  const again = useCallback(() => { StateStack.core.resetDemand(SCOPE, key); load(); }, [key, load]);
  return { ...held, again };
}
