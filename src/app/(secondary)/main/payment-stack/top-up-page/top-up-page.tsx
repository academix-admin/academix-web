'use client';

import { useState, useCallback, useEffect, useMemo } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import styles from './top-up-page.module.css';
import { useNav, useProvideObject, usePageLifecycle } from "@academix-admin/navigation-stack";
import { StateStack } from '@academix-admin/state-stack';
import { ensureSession } from '@/utils/checkers';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useUserData } from '@/lib/stacks/user-stack';
import PaymentWallet from '../payment-wallet/payment-wallet';
import PaymentMethod from '../payment-method/payment-method';
import PaymentProfile from '../payment-profile/payment-profile';
import PaymentRedirect, { useRedirectController } from '../payment-redirect/payment-redirect';
import { PaymentWalletModel } from '@/models/payment-wallet-model';
import { PaymentMethodModel } from '@/models/payment-method-model';
import { PaymentProfileModel } from '@/models/payment-profile-model';
import { usePaymentWalletModel } from '@/lib/stacks/payment-wallet-stack';
import { usePaymentMethodModel } from '@/lib/stacks/payment-method-stack';
import { usePaymentProfileModel } from '@/lib/stacks/payment-profile-stack';
import { useUserBalance } from '@/lib/stacks/user-balance-stack';
import { BottomViewer, useBottomController } from "@academix-admin/bottom-viewer";
import DialogCancel from '@/components/DialogCancel';
import LoadingView from '@/components/LoadingView/LoadingView';
import { useComponentState, getComponentStatus } from '@/hooks/use-component-state';
import ErrorView from '@/components/ErrorView/ErrorView';
import { TransactionModel } from '@/models/transaction-model';
import { useTransactionModel } from '@/lib/stacks/transactions-stack';
import { PaymentCompletionData } from '@/models/completion-data';
import { PinData } from '@/models/pin-data';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import { useDialog } from '@academix-admin/dialog-viewer';
import { Header } from '@academix-admin/header';
import { dialogLayout } from '@/styles/dialog-layout';


interface PaymentResponse {
  status: string;
  error: string | null;
  transaction_details: any;
  payment_completion_mode?: string;
  payment_completion_data?: PaymentCompletionData;
  not_set?: boolean | null;
  attempts_left?: number | null;
  locked_until?: string | null;
}

export default function TopUpPage() {
  const { theme, applyTheme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  // Names the browser tab, the back/forward entry, and the slug in a path URL.
  nav.title(t('page_title_top_up'));
  const { userData } = useUserData();
  const isTop = nav.isTop();

  const [, , , { clear: clearWallet }] = usePaymentWalletModel(lang, 'top-up-flow');
  const [, , , { clear: clearMethod }] = usePaymentMethodModel(lang, 'top-up-flow');
  const [, , , { clear: clearProfile }] = usePaymentProfileModel(lang, 'top-up-flow');
  const [userBalance] = useUserBalance(lang);
  const [transactionModels, demandTransactionModels, setTransactionModels] = useTransactionModel(lang);

  const [amount, setAmount] = useState(0);
  const [selectedWalletData, setSelectedWalletData] = useState<PaymentWalletModel | null>(null);
  const [selectedMethodData, setSelectedMethodData] = useState<PaymentMethodModel | null>(null);
  const [selectedWalletProfileData, setSelectedWalletProfileData] = useState<PaymentProfileModel | null>(null);
  const [academixProfileData, setAcademixProfileData] = useState<PaymentProfileModel | null>(null);

  const [topUpBottomViewerId, topUpBottomController, topUpBottomIsOpen] = useBottomController();
  const pinErrorDialog = useDialog();
  const ussdDialog = useDialog();
  const bankTransferDialog = useDialog();
  const [currentTransactionId, setCurrentTransactionId] = useState<string | null>(null);
  const [pinErrorType, setPinErrorType] = useState<'not_set' | 'incorrect' | 'locked' | null>(null);

  const [topUpLoading, setTopUpLoading] = useState(false);
  const redirectController = useRedirectController();

  const errorDialog = useDialog();

  // derived booleans
  const showMethods = !!selectedWalletData && amount > 0 && amount >= (selectedWalletData.paymentWalletMin || 0);
  const showProfile = !!selectedMethodData && showMethods;
  const showTopUp = !!selectedWalletProfileData && showProfile;
  const showConfirm = !!selectedWalletProfileData && !!selectedMethodData && !!academixProfileData;

  useProvideObject<PinData>('pin_controller', () => {
    return {
      inUse: showConfirm,
      action: async (pin: string) => {
        topUpBottomController.open();
        await handleTopUp(pin);
      }
    };
  }, { scope: 'pin_scope', dependencies: [showConfirm, selectedWalletProfileData, academixProfileData] });

  /** amount handler */
  const handleAmount = useCallback((newAmount: number) => {
    setAmount(newAmount);
    if (
      (!selectedWalletData ||
        newAmount <= 0 ||
        newAmount < selectedWalletData.paymentWalletMin)
      && isTop
    ) {
      // reset if amount is invalid for current wallet
      setSelectedMethodData(null);
      setSelectedWalletProfileData(null);
    }
  }, [selectedWalletData, isTop]);

  /** wallet handler */
  const handleWalletData = useCallback((wallet: PaymentWalletModel) => {
    if (wallet && selectedWalletData?.paymentWalletId !== wallet.paymentWalletId && isTop) {
      clearMethod();
      clearProfile();
      setSelectedMethodData(null);
      setSelectedWalletProfileData(null);
      topUpBottomController.close();
      setSelectedWalletData(wallet);
    }
  }, [selectedWalletData, clearMethod, clearProfile, isTop]);

  /** method handler */
  const handleMethodData = useCallback((method: PaymentMethodModel) => {
    if (method && selectedMethodData?.paymentMethodId !== method.paymentMethodId && isTop) {
      clearProfile();
      setSelectedWalletProfileData(null);
      topUpBottomController.close();
      setSelectedMethodData(method);
    }
  }, [selectedMethodData, clearProfile, isTop]);

  /** profile handler */
  const handleProfileData = useCallback((profile: PaymentProfileModel) => {
    if (profile && selectedWalletProfileData?.paymentProfileId !== profile.paymentProfileId) {
      topUpBottomController.close();
      setSelectedWalletProfileData(profile);
    }
  }, [selectedWalletProfileData]);

  /**
   * Clear this flow's scope whenever the page is LEFT — not only when the in-app back button is
   * used.
   *
   * This used to live in goBack() and cleared 'payment_flow', while the children actually store
   * under 'top-up-flow'. Two independent bugs: the wrong scope name (so the data was never cleared at
   * all), and the wrong trigger (browser Back, swipe-back and nav-bar reselect never call goBack,
   * and those became the common ways to leave once gesture/browser navigation started working).
   * The result was a previous flow's wallet, method or amount surviving into the next visit.
   *
   * Bound to the navigation lifecycle so it fires however the user leaves. See ACADEMIX_PLAN §3b:
   * anything whose lifetime is "this page/flow" belongs on the lifecycle, never in a click handler.
   */
  usePageLifecycle(nav, {
    onExit: () => { StateStack.core.clearScope('top-up-flow'); },
  });

  /** back nav */
  const goBack = async () => {
    await nav.pop();
  };

  /** New profile */
  const createProfile = async () => {
    if (!selectedWalletData || !selectedMethodData) return;
    nav.push('new_profile', { walletId: selectedWalletData.paymentWalletId, methodId: selectedMethodData.paymentMethodId, profileType: 'ProfileType.buy', scopeKey: 'top-up-flow' });
  };

  const [continueState, setContinueState] = useState('initial');

  /**
   * ONE state for the whole page, matching home-page.
   *
   * Each selector used to draw its own LoadingView/ErrorView, so the user saw them appear and
   * disappear one after another — read as loading/error flickering. They now report upward and
   * render nothing until ready; the page decides what to show, once.
   */
  const { compState, handleStateChange, resetComponentState } = useComponentState();
  const { loadedCount, errorCount, loadingCount } = useMemo(
    () => getComponentStatus(compState),
    [compState],
  );

  // These children mount progressively (a method only appears once a wallet is chosen), unlike
  // home-page where all mount at once. Drop a child's entry when it unmounts, or its last state
  // lingers in the map and the page waits forever on a component that is no longer there.
  useEffect(() => { if (!showMethods) resetComponentState('paymentMethod'); }, [showMethods, resetComponentState]);
  useEffect(() => { if (!showProfile) resetComponentState('paymentProfile'); }, [showProfile, resetComponentState]);

  // Error only on TOTAL failure — never stack an error over content that did load.
  // Targeted retry instead of window.location.reload(): bumping this re-runs the failed
  // loaders in place. A full reload throws away the whole app — the router stack, every cached
  // store, the user's scroll position and any amount they had typed — to recover from one failed
  // request.
  const [retryToken, setRetryToken] = useState(0);
  const retryFailed = useCallback(() => {
    resetComponentState();          // clear stale error/loading entries before re-running
    setRetryToken((n) => n + 1);
  }, [resetComponentState]);

  const pageError = loadedCount === 0 && errorCount > 0;
  const pageLoading = loadingCount > 0 && loadedCount === 0;

  const handleSubmit = async () => {
    // Re-entrancy guard: ignore taps while a fetch is in flight so the sheet can't flip
    // loading↔error from overlapping calls (dead-session 401s now redirect via the client gate).
    if (!userData || continueState === 'loading') return;

    try {
      setContinueState('loading');
      topUpBottomController.open();


      const { data, error } = await supabaseBrowser.rpc("create_or_get_academix_profile", {
        p_locale: lang,
      });

      if (error || (data as any)?.error) throw error || (data as any).error;

      // A NULL result is not a failure — create_or_get_academix_profile returns NULL by design
      // ("Guard: return NULL if user does not exist"). It passed the check above untouched and
      // then built PaymentProfileModel(null, ...), which either threw (indistinguishable from a
      // network error) or produced a junk profile.
      if (!data) {
        setContinueState('error_occurred');
        return;
      }

      const academixProfile = new PaymentProfileModel(data, userData.usersId);
      setContinueState('data');
      setAcademixProfileData(academixProfile);
    } catch (err) {
      console.error("[TopUP] error:", err);
      setContinueState('error_occurred');
    }
  };

  // Function to make payment API call
  const makePayment = async (jwt: string, data: any): Promise<PaymentResponse> => {
    // Direct browser → payment API Gateway (no Next proxy) so the Lambda/authorizer see the real client IP.
    const proxyUrl = 'https://vsso71jg7d.execute-api.eu-north-1.amazonaws.com/prod/make';

    try {
      const response = await fetch(proxyUrl, {
        method: 'POST',
        headers: {
          'Authorization': `Bearer ${jwt}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify(data),
      });
      return await response.json();
    } catch (error) {
      console.error("Payment API error:", error);
      throw error;
    }
  };

  // Function to handle payment completion
  const handlePaymentCompletion = async (
    paymentCompletionMode: string | undefined,
    paymentCompletionData: PaymentCompletionData | undefined,
    transactionModel: TransactionModel
  ): Promise<boolean> => {
    if (paymentCompletionMode === 'PaymentCompletion.redirect') {
      const link = paymentCompletionData?.link;
      if (link) {
        await redirectController.open(link);
      }
      return false;
    }

    if (paymentCompletionMode === 'PaymentCompletion.ussd') {
      const code = paymentCompletionData?.code;
      if (code) {
        setCurrentTransactionId(transactionModel.transactionId);
        ussdDialog.open(
          <div style={{ textAlign: 'center' }}>
            <p>{t('ussd_code_message')}</p>
            <p style={{ fontSize: '24px', fontWeight: 'bold', margin: '16px 0', color: theme === 'light' ? '#000' : '#fff' }}>
              {code}
            </p>
          </div>
        );
      }
      return true;
    }

    if (paymentCompletionMode === 'PaymentCompletion.banktransfer') {
      const bank = paymentCompletionData?.bank;
      const account = paymentCompletionData?.account;
      const amount = paymentCompletionData?.amount;
      const reference = paymentCompletionData?.reference;
      const note = paymentCompletionData?.note;
      const expire = paymentCompletionData?.expire;

      setCurrentTransactionId(transactionModel.transactionId);
      bankTransferDialog.open(
        <div style={{ textAlign: 'left' }}>
          <div style={{ marginBottom: '12px' }}>
            <strong>{t('bank_text')}:</strong> {bank}
          </div>
          <div style={{ marginBottom: '12px' }}>
            <strong>{t('account_text')}:</strong> {account}
          </div>
          <div style={{ marginBottom: '12px' }}>
            <strong>{t('amount_text')}:</strong> {amount}
          </div>
          <div style={{ marginBottom: '12px' }}>
            <strong>{t('reference_text')}:</strong> {reference}
          </div>
          {note && (
            <div style={{ marginBottom: '12px' }}>
              <strong>{t('note_text')}:</strong> {note}
            </div>
          )}
          {expire && (
            <div style={{ marginBottom: '12px', color: '#FF3B30' }}>
              <strong>{t('expires_text', { date: new Date(expire).toLocaleString() })}:</strong>
            </div>
          )}
        </div>
      );
      return true;
    }
    return false;
  };

  const handleTopUp = async (userPin: string) => {
    if (!userData || !selectedWalletProfileData || !academixProfileData) return;

    try {
      setTopUpLoading(true);
      // Session expired / revoked → sign out (AuthProvider redirects to /login), don't show a
      // generic error. Reusable across every authed action.
      const jwt = await ensureSession();
      if (!jwt) {
        setTopUpLoading(false);
        return;
      }

      // Identity, demographics, country and the Features.top_up gate are all enforced server-side
      // in /api/payment — the client sends only the action's own params (nothing bypassable).
      const requestData = {
        senderProfileId: selectedWalletProfileData.paymentProfileId,
        receiverProfileId: academixProfileData.paymentProfileId,
        amount: amount,
        type: 'TransactionType.top_up',
        paymentSessionId: 'sessionId',
        locale: lang,
        userPin: userPin
      };

      const payment = await makePayment(jwt, requestData);
      const status = payment.status;

      if (status === 'Feature.unavailable' || status === 'Region.blocked') {
        topUpBottomController.close();
        setTopUpLoading(false);
        errorDialog.open(
          <div style={{ textAlign: 'center' }}>
            <p>{t(status === 'Region.blocked' ? 'region_blocked' : 'feature_unavailable')}</p>
          </div>
        );
        return;
      }

      if (status === 'Payment.pinError') {
        topUpBottomController.close();
        setTopUpLoading(false);

        if (payment.not_set) {
          setPinErrorType('not_set');
          pinErrorDialog.open(
            <div style={{ textAlign: 'center' }}>
              <p>{t('pin_not_set_message')}</p>
            </div>
          );
        } else if ((payment.attempts_left ?? 0) > 0) {
          setPinErrorType('incorrect');
          pinErrorDialog.open(
            <div style={{ textAlign: 'center' }}>
              <p>{t('incorrect_pin_message')}</p>
              <p style={{ color: '#FF3B30', fontWeight: 600, marginTop: '8px' }}>
                {payment.attempts_left} {t('attempts_remaining')}
              </p>
            </div>
          );
        } else if (payment.locked_until) {
          setPinErrorType('locked');
          pinErrorDialog.open(
            <div style={{ textAlign: 'center' }}>
              <p style={{ color: '#FF3B30' }}>{t('pin_locked_message')}</p>
              <p style={{ marginTop: '8px' }}>
                {t('locked_until')}: {new Date(payment.locked_until).toLocaleString()}
              </p>
            </div>
          );
        }
        return;
      } else if (status === 'Payment.failed') {
        topUpBottomController.close();
        setTopUpLoading(false);
        throw new Error(payment.error ?? payment.status);
      }

      const transaction = new TransactionModel(payment.transaction_details);
      const completionMode = payment.payment_completion_mode;
      const completionData = new PaymentCompletionData(payment.payment_completion_data);

      if (payment.transaction_details) {
        const updatedModels = [transaction, ...transactionModels];
        setTransactionModels(updatedModels);
        nav.provideObject('getTransactionById', () => (id: string) => updatedModels.find(t => t.transactionId === id), { global: true, scope: 'payment-transactions' });

        if (completionMode) {
          topUpBottomController.close();
          setTopUpLoading(false);
          const shouldWaitForDialog = await handlePaymentCompletion(completionMode, completionData, transaction);
          if (!shouldWaitForDialog) {
            await nav.pushAndPopUntil('view_transaction', (entry) => entry.key === 'payment_page', { transactionId: transaction.transactionId });
          }
        } else {
          setTopUpLoading(false);
          topUpBottomController.close();
          await nav.pushAndPopUntil('view_transaction', (entry) => entry.key === 'payment_page', { transactionId: transaction.transactionId });
        }
      }

    } catch (error: any) {
      console.error("Top up error:", error);
      setTopUpLoading(false);
      errorDialog.open(
        <div style={{ textAlign: 'center' }}>
          <p>{t('error_occurred')}</p>
        </div>
      );
    }
  };

  const getUserPin = () => {
    topUpBottomController.close();
    nav.pushWith('pin', { requireObjects: ['pin_controller'] });
  };

  // Format number with commas
  const formatNumber = useCallback((num: number) => {
    return num.toFixed(2).replace(/\B(?=(\d{3})+(?!\d))/g, ",").replace('.00', '');
  }, []);

  const buildProfileView = () => {
    if (!selectedMethodData) return null;

    switch (selectedMethodData.paymentMethodChecker) {
      case 'PaymentMethod.mobile_money':
        return (
          <span className={styles.infoValue}>
            {selectedWalletProfileData?.paymentDetails?.phone || t('error_text')}
          </span>
        );

      case 'PaymentMethod.bank_transfer':
        return (
          <span className={styles.infoValue}>
            {t('error_text')}
          </span>
        );

      case 'PaymentMethod.private_account':
        return (
          <span className={styles.infoValue}>
            {t('private_account')}
          </span>
        );

      case 'PaymentMethod.e_naira':
        return (
          <span className={styles.infoValue}>
            {t('e_naira_text')}
          </span>
        );

      case 'PaymentMethod.direct_debit':
        return (
          <span className={styles.infoValue}>
            {t('direct_debit_text')}
          </span>
        );

      case 'PaymentMethod.ussd':
        return (
          <span className={styles.infoValue}>
            {selectedWalletProfileData?.paymentDetails?.bankName || t('error_text')}
          </span>
        );

      case 'PaymentMethod.opay':
        return (
          <span className={styles.infoValue}>
            {t('opay_text')}
          </span>
        );

      default:
        return (
          <span className={styles.infoValue}>
            {t('error_text')}
          </span>
        );
    }
  };

  const rate = selectedWalletData?.paymentWalletRate ?? 0;
  const fee = selectedWalletData ?
    (selectedWalletData.paymentWalletRateType === 'RateType.PERCENT'
      ? amount * (selectedWalletData.paymentWalletFee ?? 0) / 100
      : selectedWalletData.paymentWalletRateType === 'RateType.FEE'
        ? selectedWalletData.paymentWalletFee ?? 0
        : selectedWalletData.paymentWalletRateType === 'RateType.FUNCTION'
          ? Math.max(selectedWalletData.paymentWalletFeeFlat ?? 0, (amount * (selectedWalletData.paymentWalletFee ?? 0)) / 100)
          : 0
    ) : 0;

  const currency = selectedWalletData?.paymentWalletCurrency ?? "!";
  const balance = userBalance?.usersBalanceAmount ?? 0;

  return (
    <main className={`${applyTheme(styles, 'container')}`}>

      <Header title={t('top_up_text')} theme={theme} onBack={goBack} />

      <div className={styles.innerBody}>

        <PaymentWallet
          profileType={'ProfileType.buy'}
          onWalletData={handleWalletData}
          onWalletAmount={handleAmount}
          entryMode
          scopeKey="top-up-flow"
          onStateChange={(st) => handleStateChange('paymentWallet', st)}
          retryToken={retryToken}
        />

        {/* The page's single state. The selectors render nothing until ready, so this is the only
            loading/error surface in the flow — one at a time, never stacked. */}
        {pageLoading && <LoadingView />}
        {/* What comes next, until the amount is enough to choose how to pay (5.4b, 21 Dec): the
            method picker appears only from the minimum, and before, nothing said why. */}
        {selectedWalletData && !showMethods && !pageLoading && (
          <p className={styles.nextHint}>
            {t('pay_next_hint_topup', { cur: selectedWalletData.paymentWalletCurrency, min: String(selectedWalletData.paymentWalletMin ?? 0) })}
          </p>
        )}
        {pageError && (
          <ErrorView
            text={t('error_occurred')}
            buttonText={t('try_again')}
            onButtonClick={retryFailed}
          />
        )}

        {showMethods && (
          <PaymentMethod
            profileType={'ProfileType.buy'}
            walletId={selectedWalletData.paymentWalletId}
            onMethodSelect={handleMethodData}
            scopeKey="top-up-flow"
            onStateChange={(st) => handleStateChange('paymentMethod', st)}
          />
        )}

        {showProfile && (
          <>
            <PaymentProfile
              profileType={'ProfileType.buy'}
              methodId={selectedMethodData.paymentMethodId}
              methodType={selectedMethodData.paymentMethodChecker}
              onProfileSelect={handleProfileData}
              onCreateProfile={createProfile}
              scopeKey="top-up-flow"
              onStateChange={(st) => handleStateChange('paymentProfile', st)}
            />

            {selectedMethodData.paymentMethodBuyMultiple && (
              <div className={styles.profileContainer}>
                <button
                  className={styles.newProfileButton}
                  onClick={createProfile}
                >
                  + {t('new_profile')}
                </button>
              </div>
            )}
          </>
        )}

        {showTopUp && (
          <button
            type="button"
            className={styles.continueButton}
            onClick={handleSubmit}
          >
            {t('continue')}
          </button>
        )}

      </div>

      <BottomViewer
        id={topUpBottomViewerId}
        isOpen={topUpBottomIsOpen}
        onClose={topUpBottomController.close}
        backDrop={false}
        cancelButton={{
          position: "right",
          onClick: topUpBottomController.close,
          view: <DialogCancel />
        }}
        layoutProp={{
          backgroundColor: 'var(--bg)',
          handleColor: "#888",
          handleWidth: "48px",
        }}
        closeThreshold={0.2}
        zIndex={1000}
      >
        <div className={`${applyTheme(styles, 'dialogContainer')}`}>
          {(!academixProfileData && continueState === 'error_occurred') && (
            <ErrorView text="Error occurred." buttonText="Try Again" onButtonClick={handleSubmit} />
          )}

          {!academixProfileData && continueState === 'loading' && (
            <LoadingView />
          )}

          {/* Payment Confirmation UI */}
          {showConfirm && (
            <div className={styles.paymentConfirmation}>
              {/* What this step is, and every row in words (ACADEMIX_PLAN 5.4b). */}
              <h3 className={styles.confirmTitle}>{t('confirm_title_pay')}</h3>
              {/* Amounts */}
              <div className={styles.amountSection}>
                <div className={styles.amountLabel}>{t('wallet_you_pay')}</div>
                <div className={styles.currencyAmount}>
                  {currency} {formatNumber(amount)}
                </div>
                <div className={styles.amountLabel}>{t('wallet_you_get')}</div>
                <div className={styles.academixAmount}>
                  <CurrencySymbol className={styles.academixIcon} />
                  {formatNumber(amount * rate)}
                </div>
              </div>

              {/* Profile */}
              <div className={styles.infoRow}>
                <span className={styles.infoLabel}>{t('confirm_from')}</span>
                {buildProfileView()}
              </div>

              {/* Method */}
              <div className={styles.infoRow}>
                <span className={styles.infoLabel}>{t('method_text')}</span>
                <span className={styles.infoValue}>
                  {selectedMethodData?.paymentMethodIdentity || t('error_text')}
                </span>
              </div>

              {/* Rate */}
              <div className={styles.infoRow}>
                <span className={styles.infoLabel}>{t('rate_text')}</span>
                <span className={styles.infoValue}>{t('wallet_rate_line', { cur: currency, rate: String(rate) })}</span>
              </div>

              {/* Fee */}
              <div className={styles.infoRow}>
                <span className={styles.infoLabel}>{t('fee_text')}</span>
                <span className={styles.infoValue}>
                  {currency} {fee.toFixed(2)}
                </span>
              </div>

              <div className={styles.divider} />
              {/* Total amount */}
              <div className={styles.infoRow}>
                <span className={styles.infoLabel}>{t('confirm_total_pay')}</span>
                <span className={styles.infoValue}>
                  {currency} {formatNumber(amount + fee)}
                </span>
              </div>
              <div className={styles.divider} />

              {/* Pay Button */}
              <button
                onClick={getUserPin}
                type="button"
                className={styles.continueButton}
                disabled={topUpLoading}
                aria-disabled={topUpLoading}
              >
                {topUpLoading ? <span className={styles.spinner}></span> : t('pay_text')}
              </button>
            </div>
          )}
        </div>
      </BottomViewer>

      <PaymentRedirect
        controller={redirectController}
      />

      <pinErrorDialog.DialogViewer
        title={t('pin_error')}
        buttons={[
          {
            text: t('ok_text'),
            variant: 'primary',
            onClick: async () => {
              pinErrorDialog.close();
              if (pinErrorType === 'not_set') {
                setPinErrorType(null);
                await (await nav.goToGroupId('profile-stack')).push('security_verification', {
                  request: 'Pin',
                  isNew: true,
                  returnGroup: 'payment-stack'
                });
              }
            }
          }
        ]}
        showCancel={true}
        cancelText={t('cancel_text')}
        closeOnBackdrop={false}
        layoutProp={{ ...dialogLayout, margin: '16px 16px' }}
      />

      <ussdDialog.DialogViewer
        historyRoute="top-up-ussd"
        title={t('ussd_code')}
        buttons={[
          {
            text: t('ok_text'),
            variant: 'primary',
            onClick: async () => {
              ussdDialog.close();
              if (currentTransactionId) {
                await nav.pushAndPopUntil('view_transaction', (entry) => entry.key === 'payment_page', { transactionId: currentTransactionId });
              }
            }
          }
        ]}
        showCancel={false}
        closeOnBackdrop={true}
        layoutProp={{ ...dialogLayout, margin: '16px 16px' }}
      />

      <bankTransferDialog.DialogViewer
        historyRoute="top-up-bank-transfer"
        title={t('bank_transfer_details')}
        buttons={[
          {
            text: t('ok_text'),
            variant: 'primary',
            onClick: async () => {
              bankTransferDialog.close();
              if (currentTransactionId) {
                await nav.pushAndPopUntil('view_transaction', (entry) => entry.key === 'payment_page', { transactionId: currentTransactionId });
              }
            }
          }
        ]}
        showCancel={false}
        closeOnBackdrop={true}
        layoutProp={{ ...dialogLayout, margin: '16px 16px' }}
      />

      <errorDialog.DialogViewer
        historyRoute="top-up-error"
        title={t('error_text')}
        buttons={[
          {
            text: t('ok_text'),
            variant: 'primary',
            onClick: () => errorDialog.close()
          }
        ]}
        showCancel={false}
        closeOnBackdrop={true}
        layoutProp={{ ...dialogLayout, margin: '16px 16px' }}
      />
    </main>
  );
}
