'use client';

// Top up and withdraw, one flow (ACADEMIX_PLAN 5.4b, redesigned 23 Dec 2026). The two pages were 800-line copies
// of each other; their old versions are in _unused/academix-web/payment-v1/. What changed besides the look:
//  - Methods that need no details (bank transfer to a one-time account, OPay) skip "choose an account": the
//    account is got or created on Continue (submit_or_update_user_profile, safe to call twice since _pay_03).
//  - One method or one account is chosen for the person; an account just added is chosen on return.
//  - Loading and errors stay in the row they belong to; the page never stacks two states.
//  - After Pay, the confirm sheet turns into what to do next: the one-time account with Copy and the time left,
//    the USSD code with Copy and Dial, or the provider page opened from the tap (so no popup blocker).
//    Closing it, or "I've sent it", opens the transaction, where the status updates.
//  - Every message goes through t(); nothing in the flow is hard-coded English any more.

import { useState, useCallback, useEffect, useMemo } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useNav, useLocation, useProvideObject, usePageLifecycle, Scaffold } from '@academix-admin/navigation-stack';
import { StateStack } from '@academix-admin/state-stack';
import { BottomViewer, useBottomController } from '@academix-admin/bottom-viewer';
import { useDialog } from '@academix-admin/dialog-viewer';
import { Header } from '@academix-admin/header';
import { ensureSession } from '@/utils/checkers';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useUserData } from '@/lib/stacks/user-stack';
import { usePaymentMethodModel } from '@/lib/stacks/payment-method-stack';
import { usePaymentProfileModel } from '@/lib/stacks/payment-profile-stack';
import { useUserBalance } from '@/lib/stacks/user-balance-stack';
import { useTransactionModel } from '@/lib/stacks/transactions-stack';
import { useComponentState, getComponentStatus } from '@/hooks/use-component-state';
import { PaymentWalletModel } from '@/models/payment-wallet-model';
import { PaymentMethodModel } from '@/models/payment-method-model';
import { BackendPaymentProfileModel, PaymentProfileModel } from '@/models/payment-profile-model';
import { PaginateModel } from '@/models/paginate-model';
import { TransactionModel } from '@/models/transaction-model';
import { PaymentCompletionData } from '@/models/completion-data';
import { PinData } from '@/models/pin-data';
import LoadingView from '@/components/LoadingView/LoadingView';
import PageLoading from '@/components/Skeleton/PageLoading';
import ErrorView from '@/components/ErrorView/ErrorView';
import DialogCancel from '@/components/DialogCancel';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import { dialogLayout } from '@/styles/dialog-layout';
import PaymentWallet from '../payment-wallet/payment-wallet';
import PaymentMethod from '../payment-method/payment-method';
import PaymentProfile, { describeProfile } from '../payment-profile/payment-profile';
import { FinishRedirect, FinishTransfer, FinishUssd, MethodIcon, NO_DETAILS_DATA, NO_DETAILS_METHODS, money } from '../payment-ui/payment-ui';
import styles from './pay-flow.module.css';

type Kind = 'top_up' | 'withdraw';

interface PaymentResponse {
  status: string;
  error: string | null;
  transaction_details: any;
  payment_completion_mode?: string;
  payment_completion_data?: any;
  not_set?: boolean | null;
  attempts_left?: number | null;
  locked_until?: string | null;
}

type Finish = { mode: 'banktransfer' | 'ussd' | 'redirect'; data: PaymentCompletionData; transactionId: string };

const PAY_URL = 'https://vsso71jg7d.execute-api.eu-north-1.amazonaws.com/prod/make';

const feeFor = (w: PaymentWalletModel | null, amount: number) => {
  if (!w) return 0;
  const pct = (amount * (w.paymentWalletFee ?? 0)) / 100;
  switch (w.paymentWalletRateType) {
    case 'RateType.PERCENT': return pct;
    case 'RateType.FEE': return w.paymentWalletFee ?? 0;
    case 'RateType.FUNCTION': return Math.max(w.paymentWalletFeeFlat ?? 0, pct);
    default: return 0;
  }
};
const round2 = (n: number) => Math.round(n * 100) / 100;
const coins = (n: number) => n.toLocaleString('en-NG', { maximumFractionDigits: 2 });

export default function PayFlow({ kind }: { kind: Kind }) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  const buy = kind === 'top_up';
  const scope = buy ? 'top-up-flow' : 'withdraw-flow';
  const profileType = buy ? 'ProfileType.buy' : 'ProfileType.sell';
  nav.title(t(buy ? 'page_title_top_up' : 'page_title_withdraw'));
  const { userData } = useUserData();
  const isTop = nav.isTop();
  // A top up pushed from another page (an advert, a gift code) may say how many coins it needs.
  const location = useLocation();
  const needCoins = buy ? Number(location?.params?.amount ?? 0) || 0 : 0;

  const [, , , { clear: clearMethods }] = usePaymentMethodModel(lang, scope);
  const [, , , { clear: clearProfiles }] = usePaymentProfileModel(lang, scope);
  const [userBalance] = useUserBalance(lang);
  const [transactionModels, , setTransactionModels] = useTransactionModel(lang);

  const [amount, setAmount] = useState(0);
  const [wallet, setWallet] = useState<PaymentWalletModel | null>(null);
  const [method, setMethod] = useState<PaymentMethodModel | null>(null);
  const [account, setAccount] = useState<PaymentProfileModel | null>(null);
  const [academix, setAcademix] = useState<PaymentProfileModel | null>(null);

  const [sheetId, sheet, sheetOpen] = useBottomController();
  const [sheetStep, setSheetStep] = useState<'preparing' | 'prepare_failed' | 'confirm' | 'paying' | 'finish'>('preparing');
  const [finish, setFinish] = useState<Finish | null>(null);
  const pinDialog = useDialog();
  const errorDialog = useDialog();
  const [pinErrorType, setPinErrorType] = useState<'not_set' | 'incorrect' | 'locked' | null>(null);

  const needsAccount = !!method && !NO_DETAILS_METHODS.has(method.paymentMethodChecker);
  const amountOk = !!wallet && amount > 0 && amount >= (wallet.paymentWalletMin || 0);
  const showMethods = amountOk;
  const showAccount = showMethods && needsAccount;
  const ready = showMethods && !!method && (!needsAccount || !!account);

  // Fees and amounts, the same formulas the server uses (handle_user_payment / calculate_amount_with_fee).
  const rate = wallet?.paymentWalletRate ?? 0;
  const currency = wallet?.paymentWalletCurrency ?? '';
  const fee = round2(feeFor(wallet, amount));                  // in the wallet's currency
  const payTotal = round2(amount + fee);                        // top up: what leaves their bank
  const getCoins = amount * rate;                               // top up: coins they get
  const feeCoins = fee * rate;                                  // withdraw: the fee, in coins
  const coinsUsed = amount * rate + feeCoins;                   // withdraw: coins taken from the balance
  const balance = userBalance?.usersBalanceAmount ?? 0;
  const enoughBalance = buy || balance >= coinsUsed;

  /* ── choices ── */
  const onAmount = useCallback((n: number) => setAmount(n), []);
  const onWallet = useCallback((w: PaymentWalletModel) => {
    if (!w || !isTop || wallet?.paymentWalletId === w.paymentWalletId) return;
    clearMethods(); clearProfiles();
    setMethod(null); setAccount(null); setWallet(w);
  }, [wallet, isTop, clearMethods, clearProfiles]);
  const onMethod = useCallback((m: PaymentMethodModel) => {
    if (!m || !isTop || method?.paymentMethodId === m.paymentMethodId) return;
    clearProfiles(); setAccount(null); setMethod(m);
  }, [method, isTop, clearProfiles]);
  const onAccount = useCallback((p: PaymentProfileModel | null) => setAccount(p), []);

  const addAccount = () => {
    if (!wallet || !method) return;
    nav.push('new_profile', { walletId: wallet.paymentWalletId, methodId: method.paymentMethodId, profileType, scopeKey: scope });
  };

  // This flow's choices live for this visit only, however the page is left.
  usePageLifecycle(nav, { onExit: () => { StateStack.core.clearScope(scope); } });

  /* ── the page's one state ── */
  const { compState, handleStateChange, resetComponentState } = useComponentState();
  const { loadedCount, errorCount, loadingCount } = useMemo(() => getComponentStatus(compState), [compState]);
  useEffect(() => { if (!showMethods) resetComponentState('paymentMethod'); }, [showMethods, resetComponentState]);
  useEffect(() => { if (!showAccount) resetComponentState('paymentProfile'); }, [showAccount, resetComponentState]);
  const [retryToken, setRetryToken] = useState(0);
  const retry = useCallback(() => { resetComponentState(); setRetryToken((n) => n + 1); }, [resetComponentState]);
  const pageError = loadedCount === 0 && errorCount > 0;
  const pageLoading = loadingCount > 0 && loadedCount === 0;

  /* ── Continue: the accounts on both sides, then the check sheet ── */
  const ensureNoDetailsAccount = async (m: PaymentMethodModel): Promise<PaymentProfileModel> => {
    const { data, error } = await supabaseBrowser.rpc('submit_or_update_user_profile', {
      p_locale: lang,
      p_method_id: m.paymentMethodId,
      p_profile_type: profileType,
      p_profile_data: NO_DETAILS_DATA[m.paymentMethodChecker],
      ...(buy ? { p_buy_status: true } : { p_sell_status: true }),
    });
    if (error) throw error;
    if (data?.status === 'PaymentProfile.success' && data.payment_profile_details) return new PaymentProfileModel(data.payment_profile_details);
    if (data?.status !== 'PaymentProfile.exists') throw new Error(data?.status || 'no account');
    // Before _pay_03 an unchanged account answered "exists": read it back.
    const list = await supabaseBrowser.rpc(buy ? 'fetch_top_up_profiles' : 'fetch_withdraw_profiles', {
      p_locale: lang, p_limit_by: 1, p_method_id: m.paymentMethodId, p_after_profiles: new PaginateModel().toJson(),
    });
    const row = (list.data || [])[0] as BackendPaymentProfileModel | undefined;
    if (list.error || !row) throw list.error || new Error('no account');
    return new PaymentProfileModel(row);
  };

  const prepare = async () => {
    if (!userData || !method || sheetStep === 'paying') return;
    setFinish(null);
    setSheetStep('preparing');
    sheet.open();
    try {
      const [mine, acx] = await Promise.all([
        needsAccount ? Promise.resolve(account) : ensureNoDetailsAccount(method),
        supabaseBrowser.rpc('create_or_get_academix_profile', { p_locale: lang }),
      ]);
      if (acx.error || (acx.data as any)?.error || !acx.data) throw acx.error || new Error('no academix profile');
      setAccount(mine);
      setAcademix(new PaymentProfileModel(acx.data, userData.usersId));
      setSheetStep('confirm');
    } catch (err) {
      console.error('[PayFlow] prepare failed:', err);
      setSheetStep('prepare_failed');
    }
  };

  useProvideObject<PinData>('pin_controller', () => ({
    inUse: sheetStep === 'confirm' && !!academix && !!account,
    action: async (pin: string) => { sheet.open(); await pay(pin); },
  }), { scope: 'pin_scope', dependencies: [sheetStep, academix, account, amount] });

  const askPin = () => { sheet.close(); nav.pushWith('pin', { requireObjects: ['pin_controller'] }); };

  const openTransaction = async (id: string) => {
    await nav.pushAndPopUntil('view_transaction', (entry) => entry.key === 'payment_page', { transactionId: id });
  };

  const showError = (key: string) => {
    errorDialog.open(<p className={styles.dialogText}>{t(key)}</p>);
  };

  const pay = async (pin: string) => {
    if (!userData || !account || !academix) return;
    setSheetStep('paying');
    try {
      const jwt = await ensureSession();
      if (!jwt) { sheet.close(); setSheetStep('confirm'); return; }
      const res = await fetch(PAY_URL, {
        method: 'POST',
        headers: { Authorization: `Bearer ${jwt}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({
          senderProfileId: buy ? account.paymentProfileId : academix.paymentProfileId,
          receiverProfileId: buy ? academix.paymentProfileId : account.paymentProfileId,
          amount,
          type: buy ? 'TransactionType.top_up' : 'TransactionType.withdraw',
          paymentSessionId: 'sessionId',
          locale: lang,
          userPin: pin,
        }),
      });
      const payment: PaymentResponse = await res.json();

      if (payment.status === 'Feature.unavailable' || payment.status === 'Region.blocked') {
        sheet.close(); setSheetStep('confirm');
        showError(payment.status === 'Region.blocked' ? 'region_blocked' : 'feature_unavailable');
        return;
      }
      if (payment.status === 'Payment.pinError') {
        sheet.close(); setSheetStep('confirm');
        if (payment.not_set) {
          setPinErrorType('not_set');
          pinDialog.open(<p className={styles.dialogText}>{t('pin_not_set_message')}</p>);
        } else if ((payment.attempts_left ?? 0) > 0) {
          setPinErrorType('incorrect');
          pinDialog.open(<p className={styles.dialogText}>{t('incorrect_pin_message')} <strong className={styles.danger}>{payment.attempts_left} {t('attempts_remaining')}</strong></p>);
        } else if (payment.locked_until) {
          setPinErrorType('locked');
          pinDialog.open(<p className={styles.dialogText}>{t('pin_locked_message')} {t('locked_until')}: {new Date(payment.locked_until).toLocaleString()}</p>);
        }
        return;
      }
      if (payment.status === 'Payment.nameMismatch' || payment.status === 'Payment.nameUnchecked') {
        // _pay_04: withdrawals only to an account in the person's own name; nothing was created.
        sheet.close(); setSheetStep('confirm');
        showError(payment.status === 'Payment.nameMismatch' ? 'payx_name_mismatch_pay' : 'payx_name_unchecked');
        return;
      }
      if (payment.status !== 'Payment.success' || !payment.transaction_details) {
        console.error('[PayFlow] payment refused:', payment.status, payment.error);
        sheet.close(); setSheetStep('confirm');
        showError(buy ? 'payx_pay_failed' : 'payx_withdraw_failed');
        return;
      }

      const transaction = new TransactionModel(payment.transaction_details);
      const updated = [transaction, ...transactionModels];
      setTransactionModels(updated);
      nav.provideObject('getTransactionById', () => (id: string) => updated.find((x) => x.transactionId === id), { global: true, scope: 'payment-transactions' });

      const mode = (payment.payment_completion_mode || '').replace('PaymentCompletion.', '');
      if (mode === 'banktransfer' || mode === 'ussd' || mode === 'redirect') {
        setFinish({ mode, data: new PaymentCompletionData(payment.payment_completion_data), transactionId: transaction.transactionId });
        setSheetStep('finish');
        return;
      }
      sheet.close();
      await openTransaction(transaction.transactionId);
    } catch (err) {
      console.error('[PayFlow] pay failed:', err);
      sheet.close(); setSheetStep('confirm');
      showError('payx_connection_failed');
    }
  };

  const closeSheet = () => {
    sheet.close();
    if (finish) { const id = finish.transactionId; setFinish(null); setSheetStep('confirm'); void openTransaction(id); }
  };

  /* ── the check sheet ── */
  const accountLine = account && method && needsAccount ? describeProfile(account, method.paymentMethodChecker, t) : null;

  const confirm = (
    <div className={styles.confirm}>
      <h3 className={styles.sheetTitle}>{t(buy ? 'confirm_title_pay' : 'confirm_title_withdraw')}</h3>
      <div className={styles.hero}>
        <div className={styles.heroCell}>
          <span className={styles.heroLabel}>{t(buy ? 'wallet_you_pay' : 'wallet_coins_used')}</span>
          <span className={styles.heroValue}>
            {buy ? money(currency, payTotal) : <><CurrencySymbol className={styles.coin} />{coins(coinsUsed)}</>}
          </span>
        </div>
        <span className={styles.heroArrow} aria-hidden="true">
          <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M5 12h14M13 6l6 6-6 6" /></svg>
        </span>
        <div className={styles.heroCell}>
          <span className={styles.heroLabel}>{t(buy ? 'wallet_you_get' : 'wallet_you_receive')}</span>
          <span className={`${styles.heroValue} ${styles.heroGet}`}>
            {buy ? <><CurrencySymbol className={styles.coin} />{coins(getCoins)}</> : money(currency, amount)}
          </span>
        </div>
      </div>

      <div className={styles.rows}>
        <div className={styles.row}>
          <MethodIcon checker={method?.paymentMethodChecker} />
          <span className={styles.rowText}>
            <span className={styles.rowLabel}>{t('method_text')}</span>
            <span className={styles.rowValue}>{method?.paymentMethodIdentity}</span>
          </span>
        </div>
        {accountLine && (
          <div className={styles.row}>
            {accountLine.icon}
            <span className={styles.rowText}>
              <span className={styles.rowLabel}>{t(buy ? 'confirm_from' : 'confirm_to')}</span>
              <span className={styles.rowValue}>{accountLine.title}</span>
              {accountLine.note && <span className={styles.rowNote}>{accountLine.note}</span>}
            </span>
          </div>
        )}
        <div className={styles.line}><span>{buy ? t('payx_amount') : t('payx_coins_for_amount')}</span><span>{buy ? money(currency, amount) : coins(amount * rate)}</span></div>
        <div className={styles.line}><span>{t('fee_text')}</span><span>{buy ? money(currency, fee) : coins(feeCoins)}</span></div>
        <div className={styles.line}><span>{t('rate_text')}</span><span>{t('wallet_rate_line', { cur: currency, rate: String(rate) })}</span></div>
        {!buy && (
          <div className={`${styles.line} ${enoughBalance ? '' : styles.lineDanger}`}>
            <span>{t('payx_your_balance')}</span><span>{coins(balance)}</span>
          </div>
        )}
      </div>
      {!enoughBalance && <p className={styles.warn} role="alert">{t('payx_not_enough', { need: coins(coinsUsed - balance) })}</p>}

      <button type="button" className={styles.primary} onClick={askPin} disabled={!enoughBalance}>
        {buy ? t('payx_pay_amount', { amount: money(currency, payTotal) }) : t('payx_withdraw_amount', { amount: money(currency, amount) })}
      </button>
      <p className={styles.small}>{t('payx_pin_next')}</p>
    </div>
  );

  return (
    <Scaffold
      bodyClassName={styles.body}
      appBar={<Header title={t(buy ? 'top_up_text' : 'withdraw_text')} theme={theme} onBack={() => nav.pop()} position="static" />}
    >
      <div className={styles.content}>
        <PaymentWallet
          profileType={profileType}
          onWalletData={onWallet}
          onWalletAmount={onAmount}
          initialCoins={needCoins}
          entryMode
          scopeKey={scope}
          onStateChange={(st) => handleStateChange('paymentWallet', st)}
          retryToken={retryToken}
        />

        {pageLoading && <PageLoading rows={3} onRetry={retry} />}
        {pageError && <ErrorView text={t('error_occurred')} buttonText={t('try_again')} onButtonClick={retry} />}

        {wallet && !showMethods && !pageLoading && (
          <p className={styles.hint}>
            {t(buy ? 'pay_next_hint_topup' : 'pay_next_hint_withdraw', { cur: wallet.paymentWalletCurrency, min: String(wallet.paymentWalletMin ?? 0) })}
          </p>
        )}

        {showMethods && wallet && (
          <PaymentMethod
            profileType={profileType}
            walletId={wallet.paymentWalletId}
            onMethodSelect={onMethod}
            scopeKey={scope}
            onStateChange={(st) => handleStateChange('paymentMethod', st)}
          />
        )}

        {showAccount && method && (
          <PaymentProfile
            profileType={profileType}
            methodId={method.paymentMethodId}
            methodType={method.paymentMethodChecker}
            onProfileSelect={onAccount}
            onCreateProfile={addAccount}
            canAdd={buy ? !!method.paymentMethodBuyMultiple : !!method.paymentMethodSellMultiple}
            scopeKey={scope}
            onStateChange={(st) => handleStateChange('paymentProfile', st)}
          />
        )}

        {showMethods && (
          <button type="button" className={styles.primary} onClick={prepare} disabled={!ready}>
            {t('continue')}
          </button>
        )}
      </div>

      <BottomViewer
        id={sheetId}
        isOpen={sheetOpen}
        onClose={closeSheet}
        backDrop
        ariaLabel={t(buy ? 'confirm_title_pay' : 'confirm_title_withdraw')}
        cancelButton={{ position: 'right', onClick: closeSheet, view: <DialogCancel /> }}
        layoutProp={{ backgroundColor: 'var(--bg)', handleColor: '#888', handleWidth: '48px', maxWidth: '640px' }}
        disableDrag={sheetStep === 'paying'}
        closeThreshold={0.2}
        zIndex={1000}
      >
        <div className={styles.sheet}>
          {sheetStep === 'preparing' && <LoadingView text={t('payx_getting_ready')} />}
          {sheetStep === 'prepare_failed' && <ErrorView text={t('payx_prepare_failed')} buttonText={t('try_again')} onButtonClick={prepare} />}
          {sheetStep === 'paying' && <LoadingView text={t(buy ? 'payx_starting_payment' : 'payx_sending')} />}
          {sheetStep === 'confirm' && confirm}
          {sheetStep === 'finish' && finish?.mode === 'banktransfer' && (
            <FinishTransfer bank={finish.data.bank} account={finish.data.account} amount={Number(finish.data.amount ?? payTotal)}
              currency={currency} expire={finish.data.expire} onDone={closeSheet} />
          )}
          {sheetStep === 'finish' && finish?.mode === 'ussd' && (
            <FinishUssd instruction={finish.data.code} amount={payTotal} currency={currency} onDone={closeSheet} />
          )}
          {sheetStep === 'finish' && finish?.mode === 'redirect' && finish.data.link && (
            <FinishRedirect link={finish.data.link} methodName={method?.paymentMethodIdentity || ''} checker={method?.paymentMethodChecker} onDone={closeSheet} />
          )}
        </div>
      </BottomViewer>

      <pinDialog.DialogViewer
        historyRoute={`${scope}-pin-error`}
        title={t('pin_error')}
        buttons={[{
          text: pinErrorType === 'not_set' ? t('payx_set_pin') : t('ok_text'),
          variant: 'primary',
          onClick: async () => {
            pinDialog.close();
            if (pinErrorType === 'not_set') {
              setPinErrorType(null);
              await nav.push('security_verification', { request: 'Pin', isNew: true });
            }
          },
        }]}
        showCancel={pinErrorType === 'not_set'}
        cancelText={t('cancel_text')}
        closeOnBackdrop={false}
        layoutProp={{ ...dialogLayout, margin: '16px 16px' }}
      />

      <errorDialog.DialogViewer
        historyRoute={`${scope}-error`}
        title={t(buy ? 'payx_pay_failed_title' : 'payx_withdraw_failed_title')}
        buttons={[{ text: t('ok_text'), variant: 'primary', onClick: () => errorDialog.close() }]}
        showCancel={false}
        closeOnBackdrop
        layoutProp={{ ...dialogLayout, margin: '16px 16px' }}
      />
    </Scaffold>
  );
}
