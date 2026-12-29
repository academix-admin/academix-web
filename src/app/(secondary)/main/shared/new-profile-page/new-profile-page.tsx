'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { Scaffold, useNav } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { TextInput } from '@academix-admin/forms';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { useDemandState } from '@academix-admin/state-stack';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { useOpen } from '@/lib/stacks/open-stack';
import { usePaymentProfileModel } from '@/lib/stacks/payment-profile-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { type BackendPaymentProfileModel, PaymentProfileModel } from '@/models/payment-profile-model';
import { PaginateModel } from '@/models/paginate-model';
import { ProfileModel } from '@/models/profile-model';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import FeedScene from '@/components/FeedScene/FeedScene';
import PageLoading from '@/components/Skeleton/PageLoading';
import Steps, { ChoiceTiles, type Step } from '@/components/Steps/Steps';
import { BankBadge, Check, NO_DETAILS_METHODS, methodNote } from '../../payment-stack/payment-ui/payment-ui';
import AccountCard from './account-card';
import { NUBAN, findBanks, holderKey, popular, type Bank, type Wallet, type Way } from './pay-account';
import { postJson, useBanks, usePayWays } from './use-pay-ways';
import styles from './new-profile-page.module.css';
import { useStepBack } from '@/hooks/useStepBack';

/**
 * Add a payment account (owner, 27 Dec 2026), one question a screen: what it is for, the bank, the number, then "Is this you?".
 * Opened from top up or withdraw it knows the way already and starts at the bank, and saving goes back there with the account chosen.
 * The holder's name is asked for by itself once the number is whole; the server refuses an account in another name (_pay_04). Ways that
 * need nothing typed (a one-time account, OPay) are not offered here: top up makes those itself. What was typed is kept for this visit only.
 */
interface NewProfileProps { walletId?: string; methodId?: string; profileType?: string; scopeKey?: string }
type Draft = { at: number; buy: boolean | null; walletId?: string; methodId?: string; network: string | null; bank: Bank | null; number: string; holder: { key: string; name: string } | null };
const digits = (v: string, most: number) => v.replace(/\D/g, '').slice(0, most);

export default function NewProfilePage({ walletId, methodId, profileType, scopeKey = 'payment_flow' }: NewProfileProps) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  nav.title(t('page_title_new_profile'));
  const { userData } = useUserData();
  const me = userData?.usersId ?? '', inFlow = !!profileType && !!methodId;
  const EMPTY: Draft = { at: 0, buy: inFlow ? profileType === 'ProfileType.buy' : null, walletId, methodId, network: null, bank: null, number: '', holder: null };
  const [d, , setD] = useDemandState<Draft>(EMPTY, { key: `pay-account:${me}:${profileType ?? ''}:${methodId ?? ''}`, scope: 'secondary_flow', deps: [me] });
  const [profiles, , setProfiles] = usePaymentProfileModel(lang, scopeKey);
  const [typed, setTyped] = useState('');
  const [looking, setLooking] = useState<'no' | 'yes' | 'not_found' | 'failed'>('no');
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [saved, setSaved] = useState(false);
  const [currencies, setCurrencies] = useState(false);     // the list of currencies is open
  const put = useCallback((patch: Partial<Draft>) => { setD((was) => ({ ...was, ...patch })); setProblem(null); }, [setD]);

  // Only one way of money is open: there is nothing to ask first.
  const open = useOpen(), only = !inFlow && open.add !== open.out ? open.add : null, picked = d.buy ?? only, asked = inFlow || only !== null;
  const buy = picked ?? false;
  const { data, failed, again } = usePayWays(buy, d.walletId);
  const ways = (data?.ways ?? []).filter((w) => !NO_DETAILS_METHODS.has(w.payment_method_checker));
  const way: Way | undefined = ways.find((w) => w.payment_method_id === d.methodId) ?? (ways.length === 1 ? ways[0] : undefined);
  const checker = way?.payment_method_checker ?? '', byBank = checker === 'PaymentMethod.bank_transfer' || checker === 'PaymentMethod.ussd', numbered = checker === 'PaymentMethod.bank_transfer';
  const networks = checker === 'PaymentMethod.mobile_money' ? way?.payment_method_network ?? [] : [];
  const { banks, failed: banksFailed, again: banksAgain } = useBanks(way?.payment_method_id, byBank);
  const phoneLength = way?.country_phone_digit ?? 10, key = numbered ? holderKey(d.bank, d.number) : '', holder = key && d.holder?.key === key ? d.holder.name : null;

  // The name, once the number is whole. An answer for an older number is dropped.
  const ask = useRef(0);
  const find = useCallback(async (bankCode: string, number: string, forKey: string) => {
    const mine = ++ask.current;
    setLooking('yes');
    const r = await postJson<{ status: string; details?: { account_name?: string } }>('/api/account-verification', { accountNumber: number, bankCode }).catch(() => null);
    if (mine !== ask.current) return;
    const name = r?.status === 'AccountStatus.success' ? r.details?.account_name : null;
    if (name) put({ holder: { key: forKey, name } });
    setLooking(name ? 'no' : r ? 'not_found' : 'failed');
  }, [put]);
  useEffect(() => {
    if (!key || holder) { ask.current++; setLooking('no'); return; }
    void find(key.split('|')[0], key.split('|')[1], key);
  }, [key, holder, find]);

  const save = async () => {
    if (busy || !way || !userData) return;
    setBusy(true); setProblem(null);
    const details = new ProfileModel().copyWith(byBank
      ? { phone: userData.usersPhone, bankCode: d.bank?.code, bankName: d.bank?.name, ...(numbered ? { accountNumber: d.number, fullname: holder } : {}) }
      : { phone: `${way.country_phone_code ?? ''}${d.number}`.replace('+', ''), network: d.network });
    try {
      const { data: r, error } = await supabaseBrowser.rpc('submit_or_update_user_profile', {
        p_locale: lang, p_method_id: way.payment_method_id, p_profile_type: buy ? 'ProfileType.buy' : 'ProfileType.sell', p_profile_data: details.toJson(), ...(buy ? { p_buy_status: true } : { p_sell_status: true }),
      });
      if (error) throw error;
      if (r?.status === 'PaymentProfile.name_mismatch') { setProblem(t('payx_name_mismatch')); setBusy(false); return; }
      let row = r?.status === 'PaymentProfile.success' ? r.payment_profile_details as BackendPaymentProfileModel : null;
      if (r?.status === 'PaymentProfile.exists') {
        const { data: list } = await supabaseBrowser.rpc(buy ? 'fetch_top_up_profiles' : 'fetch_withdraw_profiles', { p_locale: lang, p_limit_by: 100, p_method_id: way.payment_method_id, p_after_profiles: new PaginateModel().toJson() });
        const rows = (list ?? []) as BackendPaymentProfileModel[];
        row = rows.find((x) => !numbered || x.payment_details?.account_number === d.number) ?? rows.at(-1) ?? null;
      }
      if (!row) throw new Error(r?.status ?? 'not saved');
      if (inFlow) {
        // First in the list the flow holds: it chooses this account when the person is back.
        const made = new PaymentProfileModel(row);
        setProfiles([made, ...profiles.filter((p) => p.paymentProfileId !== made.paymentProfileId)]);
        setD(EMPTY);
        await nav.pop();
        return;
      }
      setSaved(true);
    } catch (e) {
      console.error('[PaymentAccount] save failed:', e);
      setProblem(t('payx_save_failed'));
    }
    setBusy(false);
  };

  const use = t(buy ? 'pa_in' : 'pa_out');
  const card = (live: boolean) => byBank || !way
    ? <AccountCard bank={d.bank?.name} number={checker === 'PaymentMethod.ussd' ? undefined : d.number} holder={checker === 'PaymentMethod.ussd' ? undefined : holder} use={use} live={live} />
    : <AccountCard bank={d.network ?? way.payment_method_identity} number={d.number} places={phoneLength} use={use} live={live} />;
  const scene = (s: string) => <FeedScene scene={s} still />;
  const steps: Step[] = [];
  const next = (i: number) => i + 1;
  if (!asked) steps.push({ id: 'for', name: t('pa_s_for'), title: t('pa_for'), ready: d.buy !== null, problem: t('pa_for_need'), summary: use,
    body: <ChoiceTiles label={t('pa_for')} value={d.buy === null ? null : d.buy ? 'in' : 'out'} onPick={(v) => put({ ...EMPTY, buy: v === 'in', at: 1 })}
      options={[{ value: 'out', label: t('pa_out'), note: t('pa_out_note'), picture: scene('money') }, { value: 'in', label: t('pa_in'), note: t('pa_in_note'), picture: scene('world') }]} /> });
  // One way in their own currency needs no question: it stands after the rest, and the last look opens it.
  const wallet = data?.wallets.find((w) => w.payment_wallet_id === (d.walletId ?? data.walletId)), settled = ways.length === 1;
  const wayStep: Step = { id: 'way', name: t('pa_s_way'), title: t(buy ? 'pa_way_in' : 'pa_way_out'), ready: !!way, optional: settled, problem: t('pa_way_need'), summary: [way?.payment_method_identity, wallet?.payment_wallet_currency].filter(Boolean).join(', '),
    body: <div className={styles.section}>
      {ways.length ? <ChoiceTiles label={t(buy ? 'pa_way_in' : 'pa_way_out')} value={way?.payment_method_id ?? null} onPick={(id) => put({ methodId: id, ...(id === way?.payment_method_id ? {} : { network: null, bank: null, number: '' }) })}
        options={ways.map((w) => ({ value: w.payment_method_id, label: w.payment_method_identity, note: methodNote(w.payment_method_checker, t), picture: scene(w.payment_method_checker === 'PaymentMethod.bank_transfer' ? 'money' : 'tech') }))} /> : <p className={styles.said}>{t('payx_no_methods')}</p>}
      {(data?.wallets.length ?? 0) > 1 && <>
        <h3 className={styles.sub}>{t('pa_currency')}</h3>
        <ul className={styles.rows}>{data!.wallets.filter((w) => currencies || w === wallet).map((w) => (
          <li key={w.payment_wallet_id}><button type="button" className={styles.row} aria-expanded={currencies} onClick={() => { if (currencies && w !== wallet) put({ at: asked ? 0 : 1, walletId: w.payment_wallet_id, methodId: undefined, network: null, bank: null, number: '' }); setCurrencies(!currencies); }}>
            <WalletMark wallet={w} /><span>{w.payment_wallet_identity}<small>{w.payment_wallet_currency}</small></span>{w === wallet && (currencies ? <Check /> : <em>{t('tr_change')}</em>)}</button></li>
        ))}</ul>
      </>}
    </div> };
  const asksWay = !inFlow && picked !== null && !!data;
  if (asksWay && !settled) steps.push(wayStep);
  if (networks.length > 0) steps.push({ id: 'network', name: t('pa_s_network'), title: t('pa_network'), ready: !!d.network, problem: t('pa_network_need'), summary: d.network ?? '',
    body: <div className={styles.banks}>{networks.map((n) => <button key={n.identity} type="button" className={styles.bank} aria-pressed={d.network === n.identity} onClick={() => put({ network: n.identity, at: next(d.at) })}><BankBadge name={n.identity} /><span>{n.identity}</span></button>)}</div> });
  if (byBank) {
    const matches = findBanks(banks, typed), usual = popular(banks), at = steps.length;
    const pick = (b: Bank) => { setTyped(''); put({ bank: b, at: next(at) }); };
    steps.push({ id: 'bank', name: t('bank_label'), title: t('pa_bank'), note: t(checker === 'PaymentMethod.ussd' ? 'payx_add_ussd_lead' : 'pa_bank_note'), ready: !!d.bank, problem: t('pa_bank_need'), summary: d.bank?.name ?? '',
      body: <div className={styles.section}>
        <TextInput id="pay-bank" name="pay-bank" label={t('pa_find')} hint={t('pa_find_hint')} value={typed} onChange={setTyped} autoComplete="off" disabled={!banks.length} classNames={authFieldClasses('default')} />
        {!banks.length ? (banksFailed ? <p className={styles.said} role="alert">{t('payx_load_failed')}<button type="button" className={styles.quiet} onClick={banksAgain}>{t('try_again')}</button></p>
          : <div className={styles.skeletons} aria-hidden="true">{Array.from({ length: 6 }, (_, i) => <i key={i} />)}</div>)
        : typed.trim() ? (matches.length ? <ul className={styles.rows}>{matches.map((b) => <li key={`${b.id}-${b.code}`}><button type="button" className={styles.row} onClick={() => pick(b)}><BankBadge name={b.name} />{b.name}</button></li>)}</ul>
          : <p className={styles.said} role="status">{t('payx_no_bank_match')}</p>)
        : <>
          {d.bank && !usual.some((b) => b.code === d.bank!.code) && <div className={styles.banks}><button type="button" className={styles.bank} aria-pressed onClick={() => pick(d.bank!)}><BankBadge name={d.bank.name} /><span>{d.bank.name}</span></button></div>}
          {usual.length > 0 && <h3 className={styles.sub}>{t('payx_popular_banks')}</h3>}
          <div className={styles.banks}>{(usual.length ? usual : banks.slice(0, 12)).map((b) => <button key={b.code} type="button" className={styles.bank} aria-pressed={d.bank?.code === b.code} onClick={() => pick(b)}><BankBadge name={b.name} /><span>{b.name}</span></button>)}</div>
        </>}
      </div> });
  }
  if (numbered) {
    const left = NUBAN - d.number.length, wrong = looking === 'not_found' || looking === 'failed';
    const says = looking === 'yes' ? t('payx_checking_account') : looking === 'not_found' ? t('payx_account_not_found') : looking === 'failed' ? t('payx_lookup_failed') : d.number && left > 0 ? t('payx_digits_left', { n: String(left) }) : null;
    steps.push({ id: 'number', name: t('payx_account_number'), title: t('pa_number'), note: t('pa_number_note'), ready: !!holder, said: !!says, problem: t('pa_number_need'), summary: d.number,
      body: <div className={styles.section}>
        <TextInput id="pay-number" name="pay-number" label={t('payx_account_number')} hint={t('payx_account_number_hint')} value={d.number} onChange={(v) => put({ number: digits(v, NUBAN) })} inputMode="numeric" maxLength={NUBAN} autoFocus autoComplete="off" classNames={authFieldClasses(wrong ? 'error' : holder ? 'valid' : 'default')} />
        {says && <p className={styles.said} role={wrong ? 'alert' : 'status'}>{looking === 'yes' && <i className={styles.spinner} aria-hidden="true" />}{says}{looking === 'failed' && d.bank && <button type="button" className={styles.quiet} onClick={() => void find(d.bank!.code, d.number, key)}>{t('try_again')}</button>}</p>}
        {card(false)}
      </div> });
  }
  if (way && !byBank) steps.push({ id: 'phone', name: t('phone_number_label'), title: t('pa_phone'), ready: d.number.length === phoneLength, problem: t('payx_digits_left', { n: String(phoneLength - d.number.length) }), summary: `${way.country_phone_code ?? ''} ${d.number}`,
    body: <div className={styles.section}>
      <TextInput id="pay-phone" name="pay-phone" label={t('phone_number_label')} hint={t('phone_number_placeholder')} prefix={`${way.country_phone_code ?? ''} `} value={d.number} onChange={(v) => put({ number: digits(v, phoneLength) })} inputMode="numeric" maxLength={phoneLength} autoFocus classNames={authFieldClasses(d.number.length === phoneLength ? 'valid' : 'default')} />
      {card(false)}
    </div> });

  if (asksWay && settled && data.wallets.length > 1) steps.push(wayStep);

  const at = Math.min(d.at, steps.length), choosing = picked !== null;
  const back = useStepBack(saved || at === 0 ? null : at, () => { if (saved || at === 0) void nav.pop(); else put({ at: at - 1 }); });
  // Past the first question everything rests on the ways this person has.
  const waiting = !data && choosing && (at > 0 || asked);
  const nothing = !!data && choosing && !ways.length && (data.wallets.length < 2 || data.ways.length > 0) && (asked || at > 0);
  const heading = inFlow ? t(checker === 'PaymentMethod.ussd' ? 'payx_add_your_bank' : checker === 'PaymentMethod.mobile_money' ? 'payx_add_number' : 'payx_add_bank_account') : t('new_profile_text');

  return (
    <Scaffold appBar={<Header title={heading} theme={theme} onBack={back} position="static" />}>
      {saved ? (
        <div className={styles.done}>
          <h2>{t('pa_saved')}</h2><p>{t(buy ? 'pa_saved_in' : 'pa_saved_out')}</p>
          {card(true)}
          <FloatingActionSpacer /><FloatingAction label={t('steps_done')} onClick={() => { setD(EMPTY); void nav.pop(); }} align="center" wide />
        </div>
      ) : waiting ? (
        failed ? <div className={styles.failed}><p>{t('payx_load_failed')}</p><button type="button" className={styles.quiet} onClick={again}>{t('try_again')}</button></div> : <div className={styles.wait}><PageLoading card /></div>
      ) : nothing ? (
        <div className={styles.failed}><Check /><h2>{t('pa_nothing')}</h2><p>{t(buy ? 'pa_nothing_in' : 'payx_no_methods')}</p>{!asked && <button type="button" className={styles.quiet} onClick={() => put({ at: 0 })}>{t('pa_again')}</button>}</div>
      ) : (
        <Steps steps={steps} at={at} onAt={(i) => put({ at: i })} preview={card(true)} lastTitle={t(numbered ? 'pa_l_title' : 'pa_l_ready')} lastNote={t(buy ? 'payx_add_topup_lead' : 'payx_add_withdraw_lead')} error={problem}
          finish={{ label: t('payx_save_account'), run: () => void save() }} finishing={busy} />
      )}
    </Scaffold>
  );
}

/** A currency's flag, or its letters. */
function WalletMark({ wallet: w }: { wallet: Wallet }) {
  // eslint-disable-next-line @next/next/no-img-element -- a small flag from our own storage
  return w.payment_wallet_image ? <img src={w.payment_wallet_image} alt="" width={40} height={40} className={styles.flag} /> : <BankBadge name={w.payment_wallet_currency} />;
}
