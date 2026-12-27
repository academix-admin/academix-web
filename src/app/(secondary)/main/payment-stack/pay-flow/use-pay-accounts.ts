import { useCallback, useEffect, useState } from 'react';
import { supabaseBrowser } from '@/lib/supabase/client';
import { usePaymentProfileModel } from '@/lib/stacks/payment-profile-stack';
import { useLanguage } from '@/context/LanguageContext';
import { type BackendPaymentProfileModel, PaymentProfileModel } from '@/models/payment-profile-model';
import type { PaymentMethodModel } from '@/models/payment-method-model';
import { PaginateModel } from '@/models/paginate-model';
import { NO_DETAILS_DATA } from '../payment-ui/payment-ui';

const readAccounts = async (buy: boolean, lang: string, methodId: string) => {
  const { data, error } = await supabaseBrowser.rpc(buy ? 'fetch_top_up_profiles' : 'fetch_withdraw_profiles', { p_locale: lang, p_limit_by: 100, p_method_id: methodId, p_after_profiles: new PaginateModel().toJson() });
  if (error) throw error;
  return ((data ?? []) as BackendPaymentProfileModel[]).map((row) => new PaymentProfileModel(row)).reverse();   // newest first
};

/** The person's saved accounts for one way to pay. `scope` belongs to that way, so another way never shows these; Add account puts a new one first in it. */
export function usePayAccounts(buy: boolean, methodId: string | undefined, scope: string) {
  const { lang } = useLanguage();
  const [accounts, demand, setAccounts, { isHydrated }] = usePaymentProfileModel(lang, scope);
  const [state, setState] = useState<{ of: string; is: 'ready' | 'failed' } | null>(null);
  const read = useCallback(async (put: (rows: PaymentProfileModel[]) => void) => {
    if (!methodId) return;
    try { put(await readAccounts(buy, lang, methodId)); setState({ of: scope, is: 'ready' }); }
    catch (e) { console.error('[PayFlow] accounts:', e); setState({ of: scope, is: 'failed' }); }
  }, [buy, lang, methodId, scope]);
  const load = useCallback(() => { if (methodId) demand(async ({ set }) => { await read(set); }); }, [demand, methodId, read]);
  useEffect(() => { if (isHydrated) load(); }, [isHydrated, load]);
  const again = useCallback(() => { setState(null); void read(setAccounts); }, [read, setAccounts]);
  const mine = state?.of === scope ? state.is : null;
  return { accounts, ready: accounts.length > 0 || mine === 'ready', failed: !accounts.length && mine === 'failed', again };
}

/** A way that needs nothing typed (a one-time account, OPay): its account is got or made here. Safe to ask twice. */
export async function accountWithoutDetails(buy: boolean, lang: string, m: PaymentMethodModel): Promise<PaymentProfileModel> {
  const { data, error } = await supabaseBrowser.rpc('submit_or_update_user_profile', {
    p_locale: lang, p_method_id: m.paymentMethodId, p_profile_type: buy ? 'ProfileType.buy' : 'ProfileType.sell', p_profile_data: NO_DETAILS_DATA[m.paymentMethodChecker], ...(buy ? { p_buy_status: true } : { p_sell_status: true }),
  });
  if (error) throw error;
  if (data?.status === 'PaymentProfile.success' && data.payment_profile_details) return new PaymentProfileModel(data.payment_profile_details);
  const held = data?.status === 'PaymentProfile.exists' ? (await readAccounts(buy, lang, m.paymentMethodId))[0] : undefined;
  if (!held) throw new Error(data?.status || 'no account');
  return held;
}
