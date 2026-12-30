'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { Scaffold, useLocation, useNav, usePageLifecycle, useProvideObject } from '@academix-admin/navigation-stack';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { Header } from '@academix-admin/header';
import { TextInput } from '@academix-admin/forms';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { useLiveBalance } from '@/lib/stacks/user-balance-stack';
import { useHasLoginPin } from '@/lib/stacks/login-pin-stack';
import { usePhoneState } from '@/lib/stacks/phone-stack';
import { useTransactionModel } from '@/lib/stacks/transactions-stack';
import { transactionSubscriptionManager, type TransactionChangeEvent } from '@/lib/managers/TransactionSubscriptionManager';
import { supabaseBrowser } from '@/lib/supabase/client';
import { ensureSession } from '@/utils/checkers';
import { PaymentWalletModel } from '@/models/payment-wallet-model';
import { type BackendPaymentMethodModel, PaymentMethodModel } from '@/models/payment-method-model';
import { PaymentProfileModel } from '@/models/payment-profile-model';
import { TransactionModel } from '@/models/transaction-model';
import { PaymentCompletionData } from '@/models/completion-data';
import type { PinData } from '@/models/pin-data';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import PageLoading from '@/components/Skeleton/PageLoading';
import Steps, { type Step } from '@/components/Steps/Steps';
import { usePayWays } from '../../shared/new-profile-page/use-pay-ways';
import { AddRow, BankBadge, Check, MethodIcon, NO_DETAILS_METHODS, describeProfile, methodNote, money } from '../payment-ui/payment-ui';
import PayCard, { Coins, PictureCard, coinsText } from './pay-card';
import { momentWords } from '@/utils/moment-words';
import PayFinish, { type Finish } from './pay-finish';
import { amountOf, mostOut, quickAmounts, sumOf, typedAmount, type Terms } from './pay-money';
import { accountWithoutDetails, usePayAccounts } from './use-pay-accounts';
import styles from './pay-flow.module.css';
import { useStepBack } from '@/hooks/useStepBack';

/**
 * Add money and withdraw, one flow (owner, 27 Dec 2026), one question a screen: how much, how, and from or to which account when the way
 * needs one. A question with one answer, or answered the same way last time, is passed by and opens from the last look. Then the PIN, and
 * what is left to do on this same page. Opened in the middle of something (a game, an advert) it goes back there when it is done.
 * Every sum here is the server's rule (pay-money.ts); what the server answers is what counts.
 */
type Draft = { at: number; typed: string | null; inCoins: boolean; walletId?: string; methodId?: string; accountId?: string; over?: string };
type Last = { walletId?: string; methodId?: string; accountId?: string };
type Answer = { status: string; error: string | null; transaction_details: ConstructorParameters<typeof TransactionModel>[0]; payment_completion_mode?: string; payment_completion_data?: ConstructorParameters<typeof PaymentCompletionData>[0]; not_set?: boolean | null; attempts_left?: number | null; locked_until?: string | null; hold_until?: string | null };
const PAY_URL = 'https://vsso71jg7d.execute-api.eu-north-1.amazonaws.com/prod/make', START: Draft = { at: 0, typed: null, inCoins: false };

export default function PayFlow({ kind }: { kind: 'top_up' | 'withdraw' }) {
  const { theme } = useTheme(), { t, lang } = useLanguage(), nav = useNav();
  const buy = kind === 'top_up', heading = t(buy ? 'top_up_text' : 'withdraw_text');
  nav.title(t(buy ? 'page_title_top_up' : 'page_title_withdraw'));
  const { userData } = useUserData(), me = userData?.usersId;
  const need = buy ? Number(useLocation()?.params?.amount ?? 0) || 0 : 0;     // coins the page it was opened from is short of
  const [scope] = useState(() => `pay-${kind}:${nav.id}:${nav.peek()?.uid ?? ''}`);     // this visit, in this tab
  const [d, , setD] = useDemandState<Draft>(START, { key: 'draft', scope });
  const [last, , setLast] = useDemandState<Last>({}, { key: `pay-last:${kind}:${me ?? ''}`, scope: 'secondary_flow', persist: true });
  const [problem, setProblem] = useState<string | null>(null);
  const [stage, setStage] = useState<'form' | 'preparing' | 'paying' | 'finish'>('form');
  const [finish, setFinish] = useState<Finish | null>(null);
  const [currencies, setCurrencies] = useState(false);     // the list of currencies is open
  const [transactions, , setTransactions] = useTransactionModel(lang);
  const { balance, load: loadBalance } = useLiveBalance(lang);
  const { hasPin } = useHasLoginPin(me), { phone } = usePhoneState();
  const put = useCallback((patch: Partial<Draft>) => { setD((was) => ({ ...was, ...patch })); setProblem(null); }, [setD]);
  useEffect(() => { if (me) loadBalance(); }, [me, loadBalance]);

  /* What is on offer: the currency, its terms, and its ways. */
  const { data, failed, again } = usePayWays(buy, d.walletId ?? last.walletId);
  const held = useRef(!!data);
  useEffect(() => { if (held.current) again(); }, [again]);     // rates move: read behind what is shown
  const raw = data?.wallets.find((w) => w.payment_wallet_id === (d.walletId ?? last.walletId ?? data.walletId)) ?? data?.wallets[0];
  const wallet = raw ? new PaymentWalletModel(buy ? 'PaymentType.buy' : 'PaymentType.sell', raw as unknown as ConstructorParameters<typeof PaymentWalletModel>[1]) : null;
  const currency = wallet?.paymentWalletCurrency ?? '', cash = (n: number) => money(currency, n, lang);
  const terms: Terms = { rate: wallet?.paymentWalletRate ?? 0, min: wallet?.paymentWalletMin ?? 0, feeType: wallet?.paymentWalletRateType ?? '', fee: wallet?.paymentWalletFee ?? 0, flat: wallet?.paymentWalletFeeFlat ?? 0 };
  const ways = (data?.ways ?? []).map((w) => new PaymentMethodModel(w as unknown as BackendPaymentMethodModel));
  const usual = ways.find((w) => w.paymentMethodId === last.methodId), settled = ways.length === 1 || !!usual;
  const way = ways.find((w) => w.paymentMethodId === d.methodId) ?? usual ?? (ways.length === 1 ? ways[0] : undefined);
  const checker = way?.paymentMethodChecker ?? '', needsAccount = !!way && !NO_DETAILS_METHODS.has(checker);

  const accountScope = `${scope}:${way?.paymentMethodId ?? ''}`, used = useRef(new Set<string>());
  const { accounts, ready: accountsReady, failed: accountsFailed, again: accountsAgain } = usePayAccounts(buy, needsAccount ? way?.paymentMethodId : undefined, accountScope);
  useEffect(() => { used.current.add(accountScope); }, [accountScope]);
  // Exit also fires when the PIN page or Add account covers this one: only a page that has left the stack is over.
  usePageLifecycle(nav, { onExit: (c: { stack: { uid: string }[]; previous?: { uid: string } }) => { if (!c.stack.some((e) => e.uid === c.previous?.uid)) for (const s of [scope, ...used.current]) StateStack.core.clearScope(s); } }, [scope]);
  const added = d.over !== undefined && accounts[0] && accounts[0].paymentProfileId !== d.over ? accounts[0] : undefined;
  const usable = accounts.filter((a) => buy || a.ownName);      // money only goes out to the person's own name; the server says which are
  const known = usable.find((a) => a.paymentProfileId === last.accountId);
  const account = needsAccount ? added ?? usable.find((a) => a.paymentProfileId === d.accountId) ?? known ?? usable[0] : undefined;

  /* The sums. */
  const least = need && terms.rate ? String(Math.ceil(Math.max(terms.min, need / terms.rate - 1e-6))) : '';
  const typed = d.typed ?? least, amount = amountOf(terms, typed, d.inCoins, buy), sum = sumOf(terms, amount);
  const mine = balance ? Number(balance.usersBalanceAmount) : null, short = !buy && mine !== null && sum.taken > mine + 1e-6 ? sum.taken - mine : 0;
  const enough = amount > 0 && amount >= terms.min, most = buy || mine === null ? 0 : mostOut(terms, mine);
  const amountProblem = !enough ? t('am_least', { min: cash(terms.min) }) : short ? t('payx_not_enough', { need: coinsText(short, lang) }) : undefined;

  /* Paying. */
  const pending = useRef<{ mine: PaymentProfileModel; academix: PaymentProfileModel } | null>(null), busy = useRef(false), alive = useRef(true);
  useEffect(() => { alive.current = true; return () => { alive.current = false; }; }, []);
  const refuse = (say: string) => { pending.current = null; setProblem(say); setStage('form'); };

  const askPin = async () => {
    if (stage !== 'form' || !userData || !way || !wallet || (needsAccount && !account)) return;
    if (hasPin === false) { await nav.push('security_verification', { request: 'Pin', isNew: true }); return; }
    if (!buy && phone?.on && !phone.proved) { await nav.push('confirm_phone'); return; }     // money leaves only an account with a proved number (_phone_01)
    setProblem(null); setStage('preparing');
    try {
      const [own, academix] = await Promise.all([account ?? accountWithoutDetails(buy, lang, way), supabaseBrowser.rpc('create_or_get_academix_profile', { p_locale: lang })]);
      if (academix.error || !academix.data || (academix.data as { error?: string }).error) throw academix.error ?? new Error('no academix account');
      pending.current = { mine: own, academix: new PaymentProfileModel(academix.data, userData.usersId) };
      setStage('form');
      if (alive.current) nav.pushWith('pin', { requireObjects: ['pin_controller'] });
    } catch (e) { console.error('[PayFlow] prepare:', e); refuse(t('payx_prepare_failed')); }
  };

  const inPlace = !nav.getStack().some((e) => e.key === 'payment_page');
  const leave = async (id: string) => { await (inPlace ? nav.pop() : nav.pushAndPopUntil('view_transaction', (e) => e.key === 'payment_page', { transactionId: id })); };

  const pay = async (pin: string) => {
    const p = pending.current;
    if (!p || !way || busy.current) return;
    busy.current = true; setStage('paying');
    try {
      const jwt = await ensureSession();
      if (!jwt) return refuse(t('payx_prepare_failed'));
      const res = await fetch(PAY_URL, {
        method: 'POST', headers: { Authorization: `Bearer ${jwt}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({
          senderProfileId: (buy ? p.mine : p.academix).paymentProfileId, receiverProfileId: (buy ? p.academix : p.mine).paymentProfileId,
          amount, type: buy ? 'TransactionType.top_up' : 'TransactionType.withdraw', paymentSessionId: 'sessionId', locale: lang, userPin: pin,
        }),
      });
      const a: Answer = await res.json();
      if (a.status === 'Payment.pinError') return refuse(a.not_set ? t('payx_pin_not_set') : (a.attempts_left ?? 0) > 0 ? t('payx_pin_wrong', { n: String(a.attempts_left) })
        : t('payx_pin_locked', { time: a.locked_until ? new Date(a.locked_until).toLocaleTimeString(lang, { hour: 'numeric', minute: '2-digit' }) : '' }));
      if (a.status === 'Payment.pinReset') return refuse(t('payx_pin_reset', { when: momentWords(a.hold_until, lang) }));
      if (a.error === 'phone_needed') { refuse(t('payx_phone_needed')); if (alive.current) await nav.push('confirm_phone'); return; }
      const why = ({ 'Feature.unavailable': 'payx_feature_off', 'Region.blocked': 'payx_region_blocked', 'Payment.nameMismatch': 'payx_name_mismatch_pay', 'Payment.nameUnchecked': 'payx_name_unchecked' } as Record<string, string>)[a.status];
      if (why || a.status !== 'Payment.success' || !a.transaction_details) { if (!why) console.error('[PayFlow] refused:', a.status, a.error); return refuse(t(why ?? (buy ? 'payx_pay_failed' : 'payx_withdraw_failed'))); }

      const made = new TransactionModel(a.transaction_details);
      setTransactions([made, ...transactions.filter((x) => x.transactionId !== made.transactionId)]);  // its page reads it from here
      setLast({ walletId: wallet?.paymentWalletId, methodId: way.paymentMethodId, accountId: account?.paymentProfileId });
      pending.current = null;
      if (!alive.current) return;
      const mode = (a.payment_completion_mode || '').replace('PaymentCompletion.', '');
      if (mode === 'banktransfer' || mode === 'ussd' || mode === 'redirect') {
        setFinish({ mode, data: new PaymentCompletionData(a.payment_completion_data), transactionId: made.transactionId, total: sum.total, currency, coins: sum.coins, way: way.paymentMethodIdentity, checker });
        setStage('finish');
      } else await leave(made.transactionId);
    } catch (e) { console.error('[PayFlow] pay:', e); refuse(t('payx_connection_failed')); }
    finally { busy.current = false; }
  };
  const goesTo = !buy && account ? describeProfile(account, checker, t).title : null;
  const whatFor = useRef(''); whatFor.current = buy ? t('pin_pay', { amount: cash(sum.total) }) : t(goesTo ? 'pin_send_to' : 'pin_send', { amount: cash(amount), to: goesTo ?? '' });
  const payNow = useRef(pay);
  payNow.current = pay;
  // The PIN page may be handed an object made before the accounts were ready, so both answers are read when asked.
  useProvideObject<PinData>('pin_controller', () => ({ get inUse() { return !!pending.current; }, get what() { return whatFor.current; }, action: (pin: string) => payNow.current(pin) }), { scope: 'pin_scope', dependencies: [stage] });

  // While they are paying, the money may land: this page says so itself.
  const waitingFor = finish?.transactionId;
  useEffect(() => {
    if (!waitingFor) return;
    const changed = ({ newRecord: x }: TransactionChangeEvent) => {
      if (x?.transactionId === waitingFor) setTransactions((was) => was.map((m) => (m.transactionId === waitingFor ? TransactionModel.from(m).copyWith({ transactionReceiverStatus: x.transactionReceiverStatus, transactionSenderStatus: x.transactionSenderStatus }) : m)));
    };
    transactionSubscriptionManager.attachListener(changed);
    if (transactionSubscriptionManager.addTransactionId(waitingFor, { override: false, update: false })) transactionSubscriptionManager.updateSubscription();
    return () => transactionSubscriptionManager.removeListener(changed);
  }, [waitingFor, setTransactions]);
  const arrived = !!waitingFor && transactions.find((x) => x.transactionId === waitingFor)?.transactionReceiverStatus === 'TransactionStatus.success';

  /* The questions. */
  const flag = (w: { payment_wallet_image?: string | null; payment_wallet_currency: string }, size: number) =>
    // eslint-disable-next-line @next/next/no-img-element -- a small flag from our own storage
    w.payment_wallet_image ? <img src={w.payment_wallet_image} alt="" width={size} height={size} className={styles.flag} /> : <BankBadge name={w.payment_wallet_currency} size="sm" />;
  const many = (data?.wallets.length ?? 0) > 1;
  const quick = buy ? quickAmounts(terms.min) : quickAmounts(terms.min, most).slice(0, 3);     // and All
  const set = (n: number) => put({ typed: String(n), inCoins: false });
  const steps: Step[] = [{
    id: 'amount', name: t('payx_amount'), title: t(buy ? 'am_how' : 'am_out'), note: need && buy ? t('am_need', { coins: coinsText(need, lang) }) : !buy && mine !== null ? t('am_have', { coins: coinsText(mine, lang) }) : undefined,
    ready: enough && !short, problem: amountProblem, said: enough && !!short, summary: cash(amount),
    body: <div className={styles.section}>
      <div className={styles.box}>
        <TextInput id="pay-amount" name="pay-amount" aria-label={t(buy ? 'am_how' : 'am_out')} hint="0" value={typed} onChange={(v) => put({ typed: typedAmount(v) })} inputMode="decimal" autoComplete="off"
          classNames={{ root: styles.boxRoot, field: styles.boxField, input: `${styles.boxInput} ${typed.length > 8 ? styles.boxLong : ''}`, prefix: styles.boxPrefix }}
          prefix={d.inCoins ? <span className={styles.unit}><CurrencySymbol size={28} />{t('am_coins')}</span>
            : many ? <button type="button" className={styles.unit} aria-expanded={currencies} aria-label={t('wallet_change')} onClick={() => setCurrencies(!currencies)}>{raw && flag(raw, 30)}{currency}<svg viewBox="0 0 24 24" width="18" height="18" fill="currentColor" aria-hidden="true"><path d="M6 9h12l-6 7z" /></svg></button>
            : <span className={styles.unit}>{raw && flag(raw, 30)}{currency}</span>} />
      </div>
      {currencies && !d.inCoins ? (
        <ul className={styles.list}>{data!.wallets.map((w) => <li key={w.payment_wallet_id}><button type="button" aria-pressed={w === raw} onClick={() => { setCurrencies(false); if (w !== raw) put({ walletId: w.payment_wallet_id, methodId: undefined, accountId: undefined, over: undefined, typed: need ? null : '' }); }}>
          {flag(w, 40)}<span><b>{w.payment_wallet_identity}</b><small>{w.payment_wallet_currency}</small></span>{w === raw && <Check />}</button></li>)}</ul>
      ) : <>
        {(quick.length > 0 || most >= terms.min) && <div className={styles.quick}>
          {quick.map((n) => <button key={n} type="button" aria-pressed={!d.inCoins && amount === n} onClick={() => set(n)}>{cash(n)}</button>)}
          {!buy && most > 0 && most >= terms.min && <button type="button" aria-pressed={amount === most} onClick={() => set(most)}>{t('am_all')}</button>}
        </div>}
        <div className={styles.live} aria-live="polite">
          {amount > 0 && !enough ? <p className={styles.low}>{amountProblem}</p>
            : short ? <p className={styles.low} role="alert">{amountProblem}</p>
            : <><p>{t(buy ? (d.inCoins ? 'payx_you_pay' : 'payx_you_get') : d.inCoins ? 'payx_you_receive' : 'payx_coins_used')}<b>{d.inCoins ? cash(buy ? sum.total : amount) : <Coins n={buy ? sum.coins : sum.taken} size={30} />}</b></p>
              <small>{amount > 0 && buy ? (d.inCoins ? t('am_with_fee', { amount: cash(amount), fee: cash(sum.fee) }) : t('am_pay_fee', { total: cash(sum.total), fee: cash(sum.fee) })) : t('wallet_rate_line', { cur: currency, rate: terms.rate.toLocaleString(lang, { maximumFractionDigits: 4 }) })}</small></>}
        </div>
        <button type="button" className={styles.quiet} onClick={() => put({ inCoins: !d.inCoins, typed: amount ? String(d.inCoins ? amount : sum.coins) : '' })}>{d.inCoins ? t('am_by_money', { cur: currency }) : t('am_by_coins')}</button>
      </>}
    </div>,
  }];
  if (data) steps.push({
    id: 'way', name: t('pa_s_way'), title: t(buy ? 'pa_way_in' : 'pa_way_out'), ready: !!way, optional: settled, problem: ways.length ? t('pa_way_need') : t('payx_no_methods'), summary: way?.paymentMethodIdentity ?? '',
    body: ways.length ? <ul className={styles.picks} role="radiogroup" aria-label={t(buy ? 'pa_way_in' : 'pa_way_out')}>{ways.map((w) => (
      <li key={w.paymentMethodId}><button type="button" role="radio" aria-checked={w.paymentMethodId === way?.paymentMethodId} onClick={() => put({ methodId: w.paymentMethodId, ...(w.paymentMethodId === way?.paymentMethodId ? {} : { accountId: undefined, over: undefined }) })}>
        <MethodIcon checker={w.paymentMethodChecker} /><span><b>{w.paymentMethodIdentity}</b><small>{methodNote(w.paymentMethodChecker, t)}</small></span>{w.paymentMethodId === way?.paymentMethodId && <Check />}</button></li>
    ))}</ul> : <p className={styles.said}>{t('payx_no_methods')}</p>,
  });
  if (needsAccount && way) {
    const add = () => { put({ over: accounts[0]?.paymentProfileId ?? '' }); void nav.push('new_profile', { walletId: way.paymentWalletId || wallet?.paymentWalletId, methodId: way.paymentMethodId, profileType: buy ? 'ProfileType.buy' : 'ProfileType.sell', scopeKey: accountScope }); };
    const phone = checker === 'PaymentMethod.mobile_money', addText = t(phone ? 'payx_add_number' : checker === 'PaymentMethod.ussd' ? 'payx_add_your_bank' : 'payx_add_bank_account');
    const shown = account && describeProfile(account, checker, t), none = accountsReady && !accounts.length, asks = t(!buy ? 'am_where' : phone ? 'am_from_number' : 'am_from_bank');
    steps.push({
      id: 'account', name: t(buy ? 'payx_paying_from' : 'payx_paid_to'), title: asks, note: buy ? undefined : t('payx_add_withdraw_lead'), ready: !!account, optional: !!known, problem: accountsReady ? t('am_account_need') : t(accountsFailed ? 'payx_load_failed' : 'loading'), summary: shown ? <>{shown.title}{!buy && shown.note && <small className={styles.holder}>{shown.note}</small>}</> : '',
      ...(none ? { nextLabel: addText, onNext: () => { add(); return true; } } : {}),
      body: accountsFailed ? <p className={styles.said} role="alert">{t('payx_load_failed')}<button type="button" className={styles.quiet} onClick={accountsAgain}>{t('try_again')}</button></p>
        : !accountsReady ? <div className={styles.wait} role="status" aria-label={t('loading')}><i /><i /></div>
        : none ? <div className={styles.onPhone}><PictureCard live><div className={styles.cardWords}><b className={styles.bigSum}>{cash(buy ? sum.total : amount)}</b><span className={styles.cardBank}>{t('payx_add_note')}</span></div></PictureCard></div>
        : <><ul className={styles.picks} role="radiogroup" aria-label={asks}>{accounts.map((a) => { const one = describeProfile(a, checker, t), on = a.paymentProfileId === account?.paymentProfileId, closed = !buy && !a.ownName; return (
            <li key={a.paymentProfileId}><button type="button" role="radio" aria-checked={on} disabled={closed} onClick={() => put({ accountId: a.paymentProfileId, over: undefined })}>{one.icon}<span><b>{one.title}</b>{one.note && <small>{one.note}</small>}{closed && <small>{t('payx_other_name')}</small>}</span>{on && <Check />}</button></li>); })}</ul>
          {(buy ? way.paymentMethodBuyMultiple : way.paymentMethodSellMultiple) && <AddRow text={addText} onClick={add} />}</>,
    });
  }

  const at = Math.min(d.at, steps.length), card = <PayCard buy={buy} sum={sum} currency={currency} rate={terms.rate} live />;
  // Paying: Back waits for the answer. Finished: Back opens the payment, as the button does.
  const back = useStepBack(finish ? 'finish' : stage === 'paying' ? 'paying' : at === 0 ? null : at, () => {
    if (stage === 'paying') return;                                        // the money is being asked for: there is an answer coming
    if (finish) { void leave(finish.transactionId); return; }
    if (at === 0) { void nav.pop(); return; }
    let to = at - 1;                                                       // over the questions that were passed by
    while (to > 0 && steps[to].optional) to--;
    put({ at: to });
  });
  return (
    <Scaffold appBar={<Header title={heading} theme={theme} onBack={back} position="static" />}>
      {stage === 'paying' ? (
        <div className={styles.finish} role="status"><h2>{t(buy ? 'payx_starting_payment' : 'payx_sending')}</h2><p>{t('am_keep_open')}</p><PictureCard live><p className={styles.arrived}><i className={styles.spinner} aria-hidden="true" />{cash(buy ? sum.total : amount)}</p></PictureCard></div>
      ) : finish ? (
        <PayFinish finish={finish} arrived={arrived} onDone={() => void leave(finish.transactionId)} onAgain={() => { setFinish(null); setStage('form'); put({ at: steps.length }); }} />
      ) : !data || !wallet ? (
        failed || data ? <div className={styles.failed}><p>{t(failed ? 'payx_load_failed' : 'payx_no_methods')}</p><button type="button" className={styles.quiet} onClick={again}>{t('try_again')}</button></div> : <div className={styles.waitPage}><PageLoading card /></div>
      ) : (
        <Steps steps={steps} at={at} onAt={(i) => put({ at: i })} preview={card} lastTitle={t(buy ? 'payx_check_pay' : 'payx_check_withdraw')} lastNote={hasPin === false ? t('payx_pin_not_set') : t('payx_pin_next')} error={problem}
          finish={{ label: hasPin === false ? t('payx_set_pin') : buy ? t('payx_pay_amount', { amount: cash(sum.total) }) : t('payx_withdraw_amount', { amount: cash(amount) }), run: () => void askPin() }} finishing={stage === 'preparing'} />
      )}
    </Scaffold>
  );
}
