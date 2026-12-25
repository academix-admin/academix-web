'use client';

import { RefreshIcon } from '@/components/HeaderIcons/HeaderIcons';
import { useEffect, useRef, useState, useCallback } from 'react';
import { ensureSession } from '@/utils/checkers';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import styles from './view-transaction-page.module.css';
import { useNav, usePageLifecycle, useObject, Scaffold } from "@academix-admin/navigation-stack";
import { TransactionModel } from '@/models/transaction-model';
import { useTransactionModel } from '@/lib/stacks/transactions-stack';
import { transactionSubscriptionManager } from '@/lib/managers/TransactionSubscriptionManager';
import { TransactionChangeEvent } from '@/lib/managers/TransactionSubscriptionManager';
import { poolsSubscriptionManager } from '@/lib/managers/PoolsQuizTopicSubscriptionManager';
import { PoolChangeEvent } from '@/lib/managers/PoolsQuizTopicSubscriptionManager';
import { PaymentDetails } from '@/models/payment-details';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useDialog } from '@academix-admin/dialog-viewer';
import { useUserData } from '@/lib/stacks/user-stack';
import PageLoading from '@/components/Skeleton/PageLoading';
import ErrorView from '@/components/ErrorView/ErrorView';
import { Header } from '@academix-admin/header';
import { dialogLayout } from '@/styles/dialog-layout';
import { copyToClipboard } from '@/utils/clipboard';
import { useTopViewer } from '@/lib/TopViewer';

interface ViewTransactionProps {
  transactionId: string;
}

export default function ViewTransactionPage(props: ViewTransactionProps) {
  const { theme, applyTheme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  // Names the browser tab, the back/forward entry, and the slug in a path URL.
  nav.title(t('page_title_view_transaction'));
  const isTop = nav.isTop();
  const { transactionId } = props;
  const getTransactionByIdObj = useObject<(id: string) => TransactionModel | undefined>('getTransactionById', { global: true, scope: 'payment-transactions' });
  const [transactionModels, , setTransactionModels] = useTransactionModel(lang);

  const { userData } = useUserData();
  const [currentTransaction, setCurrentTransaction] = useState<TransactionModel | null>(null);
  const [isRefreshing, setIsRefreshing] = useState(false);
  const reading = useRef(false);
  const [failed, setFailed] = useState(false);
  const successDialog = useDialog();
  const accountDialog = useDialog();
  const { showToast, ToastComponent } = useTopViewer();
  // Copy, with a word back so the person knows it worked (5.4b: the button gave no sign).
  const copy = async (value: string) => {
    try { await copyToClipboard(value); showToast(t('vtx_copied'), 'success'); }
    catch { showToast(t('copy_failed') || 'Could not copy', 'error'); }
  };

  // Fetch transaction from database as fallback
  const fetchTransactionFromDB = useCallback(async () => {
    if (!userData || reading.current) return;

    try {
      reading.current = true;
      setFailed(false);
      const { data, error } = await supabaseBrowser.rpc('fetch_user_transaction_by_id', {
        p_locale: lang,
        p_transaction_id: transactionId
      });

      if (error) {
        console.error('[ViewTransaction] fetch error:', error);
        setFailed(true);
        return;
      }

      if (data) {
        const transaction = new TransactionModel(data);
        setCurrentTransaction(transaction);
        
        // Subscribe to transaction updates if it's pending
        const senderStatus = transaction.transactionSenderStatus;
        const receiverStatus = transaction.transactionReceiverStatus;

        if (senderStatus === 'TransactionStatus.pending' || receiverStatus === 'TransactionStatus.pending') {
          const added = transactionSubscriptionManager.addTransactionId(
            transaction.transactionId,
            {
              override: false,
              update: true
            }
          );
          if (added) {
            transactionSubscriptionManager.updateSubscription();
          }
        }
      } else {
        setFailed(true);
      }
    } catch (err) {
      console.error('[ViewTransaction] fetch error:', err);
      setFailed(true);
    } finally {
      reading.current = false;
    }
  }, [userData, lang, transactionId]);

  // Handle pool changes - if pool is removed, pop the page
  const handlePoolChange = useCallback((event: PoolChangeEvent) => {
    const { eventType, oldRecordId: poolsId } = event;
    if (eventType === 'DELETE' && poolsId && currentTransaction?.poolsId === poolsId) {
      nav.pop();
    }
  }, [currentTransaction, nav]);

  // Handle transaction changes - update current transaction or pop if deleted
  const handleTransactionChange = useCallback((event: TransactionChangeEvent) => {
    const { eventType, newRecord: transaction, oldRecordId: transactionId } = event;

    if (eventType === 'DELETE' && transactionId === currentTransaction?.transactionId) {
      // Transaction was deleted, pop the page
      nav.pop();
    } else if (transaction && transaction.transactionId === currentTransaction?.transactionId) {
      // Transaction was updated, update current transaction
      const updatedTransaction = TransactionModel.from(currentTransaction);
      const newTransaction = updatedTransaction.copyWith({
        transactionReceiverStatus: transaction.transactionReceiverStatus,
        transactionSenderStatus: transaction.transactionSenderStatus
      });
      setCurrentTransaction(newTransaction);

      // Remove subscription if transaction is no longer pending
      if (shouldRemoveTransactionSubscription(newTransaction)) {
        transactionSubscriptionManager.removeTransactionId(transaction.transactionId);
      }
    }
  }, [currentTransaction, nav]);

  function shouldRemoveTransactionSubscription(updatedTransaction?: TransactionModel | null): boolean {
    if (!updatedTransaction) return false;

    const senderStatus = updatedTransaction.transactionSenderStatus;
    const receiverStatus = updatedTransaction.transactionReceiverStatus;

    return senderStatus != 'TransactionStatus.pending' && receiverStatus != 'TransactionStatus.pending';
  }

  const refreshTransaction = useCallback(async (transaction: TransactionModel) => {
    if (isRefreshing) return;
    try {
      setIsRefreshing(true);
      const jwt = await ensureSession();
      if (!jwt) return;

      const response = await fetch('/api/refresh-transaction', {
        method: 'POST',
        headers: {
          'Authorization': `Bearer ${jwt}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({ transactionId: transaction.transactionId }),
      });

      const data = await response.json();

      if (data.status === 'RefreshStatus.success' && data.transaction_update) {
        const update = data.transaction_update;
        const updated = TransactionModel.from(transaction).copyWith({
          transactionSenderStatus: update.transaction_sender_status,
          transactionReceiverStatus: update.transaction_receiver_status,
        });
        setCurrentTransaction(updated);
        
        // ✅ Update global transactionModels array
        const updatedModels = transactionModels.map((m) => 
          m.transactionId === transaction.transactionId ? updated : m
        );
        setTransactionModels(updatedModels);
        
        if (shouldRemoveTransactionSubscription(updated)) {
          transactionSubscriptionManager.removeTransactionId(transaction.transactionId);
        }
        successDialog.open(
          <div style={{ textAlign: 'center' }}>
            <p>{t('refresh_success_message')}</p>
          </div>
        );
      }
    } catch (err) {
      console.error('[ViewTransaction] refresh error:', err);
    } finally {
      setIsRefreshing(false);
    }
  }, [isRefreshing, transactionModels, setTransactionModels]);

  usePageLifecycle(nav, {
    onEnter: ({ current }) => {
      // Auto-refresh on enter if either status is pending
      if (!currentTransaction) return;
      const { transactionSenderStatus, transactionReceiverStatus } = currentTransaction;
      if (
        transactionSenderStatus === 'TransactionStatus.pending' ||
        transactionReceiverStatus === 'TransactionStatus.pending'
      ) {
        refreshTransaction(currentTransaction);
      }
    },
  }, [transactionId, currentTransaction, refreshTransaction]);

  // Subscribe to transaction changes
  useEffect(() => {
    transactionSubscriptionManager.attachListener(handleTransactionChange);

    return () => {
      transactionSubscriptionManager.removeListener(handleTransactionChange);
    };
  }, [handleTransactionChange]);

  // Subscribe to pool changes
  useEffect(() => {
    poolsSubscriptionManager.attachListener(handlePoolChange);

    return () => {
      poolsSubscriptionManager.removeListener(handlePoolChange);
    };
  }, [handlePoolChange]);

  useEffect(() => {
    if (!getTransactionByIdObj.isProvided) return;

    const getTransaction = getTransactionByIdObj.getter();
    const transaction = getTransaction?.(transactionId);

    if (transaction) {
      setCurrentTransaction(transaction);

      // Subscribe to transaction updates if it's pending
      const senderStatus = transaction.transactionSenderStatus;
      const receiverStatus = transaction.transactionReceiverStatus;

      if (senderStatus === 'TransactionStatus.pending' || receiverStatus === 'TransactionStatus.pending') {
        const added = transactionSubscriptionManager.addTransactionId(
          transaction.transactionId,
          {
            override: false,
            update: true
          }
        );
        if (added) {
          transactionSubscriptionManager.updateSubscription();
        }
      }
    } else {
      // Fallback: fetch from database if not in cache
      fetchTransactionFromDB();
    }
  }, [getTransactionByIdObj.isProvided, getTransactionByIdObj.getter, transactionId, fetchTransactionFromDB]);

  /** back nav */
  const goBack = async () => {
    await nav.pop();
  };

  const getTransactionTypeText = (transactionType: string | undefined | null): string => {
    switch (transactionType) {
      case 'TransactionType.top_up':
        return t('top_up_text');
      case 'TransactionType.withdraw':
        return t('withdraw_text');
      case 'TransactionType.payment':
        return t('payment_text');
      case 'TransactionType.quiz':
        return t('quiz_payment_text');
      case 'TransactionType.participation':
        return t('participation_fee_text');
      case 'TransactionType.buy_in':
        return t('buy_in_text');
      default:
        return t('transaction_text');
    }
  };

  const getPaymentMethodName = (paymentMethod: string | undefined | null): string => {
    switch (paymentMethod) {
      case 'PaymentMethod.mobile_money':
        return t('mobile_money_text');
      case 'PaymentMethod.e_naira':
        return t('e_naira_text');
      case 'PaymentMethod.private_account':
        return t('private_account_text');
      case 'PaymentMethod.opay':
        return t('opay_text');
      case 'PaymentMethod.academix_coin':
        return t('academix_coin_text');
      case 'PaymentMethod.bank_transfer':
        return t('bank_transfer_text');
      default:
        return t('account_text');
    }
  };

  const getTransactionStatus = (status: string | undefined | null): string => {
    switch (status) {
      case 'TransactionStatus.success':
        return t('tx_status_success');
      case 'TransactionStatus.failed':
        return t('tx_status_failed');
      case 'TransactionStatus.pending':
        return t('tx_status_pending');
      case 'TransactionStatus.cancelled':
        return t('tx_status_cancelled');
      default:
        return t('tx_status_unknown');
    }
  };

  const getStatusClass = (status: string | null): string => {
    switch (status) {
      case 'TransactionStatus.success':
        return styles.statusCompleted;
      case 'TransactionStatus.failed':
        return styles.statusFailed;
      case 'TransactionStatus.pending':
        return styles.statusPending;
      case 'TransactionStatus.cancelled':
        return styles.statusCancelled;
      default:
        return styles.statusUnknown;
    }
  };

  const getIconClass = (status: string | null): string => {
    switch (status) {
      case 'TransactionStatus.success':
        return styles.iconCompleted;
      case 'TransactionStatus.failed':
        return styles.iconFailed;
      case 'TransactionStatus.pending':
        return styles.iconPending;
      case 'TransactionStatus.cancelled':
        return styles.iconCancelled;
      default:
        return styles.iconUnknown;
    }
  };

  const getStatusIcon = (status: string | null): React.JSX.Element => {
    switch (status) {
      case 'TransactionStatus.success':
        return (
          <svg className={`${styles.statusIcon} ${styles.iconSuccess}`} viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
            <path d="M9 12L11 14L15 10M21 12C21 16.9706 16.9706 21 12 21C7.02944 21 3 16.9706 3 12C3 7.02944 7.02944 3 12 3C16.9706 3 21 7.02944 21 12Z" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
        );
      case 'TransactionStatus.failed':
        return (
          <svg className={`${styles.statusIcon} ${styles.statusFailed}`} viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
            <path d="M10 14L12 12M12 12L14 10M12 12L10 10M12 12L14 14M21 12C21 16.9706 16.9706 21 12 21C7.02944 21 3 16.9706 3 12C3 7.02944 7.02944 3 12 3C16.9706 3 21 7.02944 21 12Z" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
        );
      case 'TransactionStatus.pending':
        return (
          <svg className={`${styles.statusIcon} ${styles.statusPending}`} viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
            <path d="M12 8V12L15 15M21 12C21 16.9706 16.9706 21 12 21C7.02944 21 3 16.9706 3 12C3 7.02944 7.02944 3 12 3C16.9706 3 21 7.02944 21 12Z" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
        );
      case 'TransactionStatus.cancelled':
        return (
          <svg className={`${styles.statusIcon} ${styles.statusCancelled}`} viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
            <path d="M6 18L18 6M6 6L18 18" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
        );
      default:
        return (
          <svg className={`${styles.statusIcon} ${styles.statusUnknown}`} viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
            <path d="M8 12H8.01M12 12H12.01M16 12H16.01M21 12C21 16.9706 16.9706 21 12 21C7.02944 21 3 16.9706 3 12C3 7.02944 7.02944 3 12 3C16.9706 3 21 7.02944 21 12Z" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
        );
    }
  };


  const getTransactionIcon = (transactionType: string | undefined | null): React.JSX.Element => {
    switch (transactionType) {
      case 'TransactionType.top_up':
        return <svg className={styles.transactionIcon} fill="none" height="20" viewBox="0 0 20 20" width="20" xmlns="http://www.w3.org/2000/svg">
          <path
            d="M16.432 6.75L19.637 3.545C20 5.009 20 7.04 20 10C20 14.714 20 17.071 18.535 18.535C17.072 20 14.714 20 10 20C5.286 20 2.929 20 1.464 18.535C0 17.072 0 14.714 0 10C0 5.286 0 2.929 1.464 1.464C2.93 0 5.286 0 10 0C12.96 0 14.991 -8.9407e-08 16.455 0.363L13.25 3.568V3C13.25 2.40326 13.0129 1.83097 12.591 1.40901C12.169 0.987053 11.5967 0.75 11 0.75C10.4033 0.75 9.83097 0.987053 9.40901 1.40901C8.98705 1.83097 8.75 2.40326 8.75 3V9C8.75 9.59674 8.98705 10.169 9.40901 10.591C9.83097 11.0129 10.4033 11.25 11 11.25H17C17.5967 11.25 18.169 11.0129 18.591 10.591C19.0129 10.169 19.25 9.59674 19.25 9C19.25 8.40326 19.0129 7.83097 18.591 7.40901C18.169 6.98705 17.5967 6.75 17 6.75H16.432Z"
            fill="currentColor"
          />
          <path
            d="M17 9.75003C17.1989 9.75003 17.3897 9.67101 17.5303 9.53036C17.671 9.38971 17.75 9.19894 17.75 9.00003C17.75 8.80112 17.671 8.61035 17.5303 8.4697C17.3897 8.32905 17.1989 8.25003 17 8.25003H12.81L19.53 1.53003C19.6625 1.38785 19.7346 1.19981 19.7312 1.00551C19.7277 0.811206 19.649 0.625821 19.5116 0.488408C19.3742 0.350995 19.1888 0.272283 18.9945 0.268855C18.8002 0.265426 18.6122 0.33755 18.47 0.47003L11.75 7.19003V3.00003C11.75 2.80112 11.671 2.61035 11.5303 2.4697C11.3897 2.32905 11.1989 2.25003 11 2.25003C10.8011 2.25003 10.6103 2.32905 10.4697 2.4697C10.329 2.61035 10.25 2.80112 10.25 3.00003V9.00003C10.25 9.41403 10.586 9.75003 11 9.75003H17Z"
            fill="currentColor"
          />
        </svg>;
      default:
        return <svg className={styles.transactionIcon} fill="none" height="14" viewBox="0 0 19 14" width="19" xmlns="http://www.w3.org/2000/svg">
          <path
            d="M3.26562 0C2.39953 0 1.5689 0.33802 0.956479 0.939699C0.344056 1.54138 0 2.35743 0 3.20833V4.66667H19V3.20833C19 2.35743 18.6559 1.54138 18.0435 0.939699C17.4311 0.33802 16.6005 0 15.7344 0H3.26562ZM19 5.83333H0V10.7917C0 11.6426 0.344056 12.4586 0.956479 13.0603C1.5689 13.662 2.39953 14 3.26562 14H15.7344C16.6005 14 17.4311 13.662 18.0435 13.0603C18.6559 12.4586 19 11.6426 19 10.7917V5.83333ZM13.6562 10.5H16.0312C16.1887 10.5 16.3397 10.5615 16.4511 10.6709C16.5624 10.7802 16.625 10.9286 16.625 11.0833C16.625 11.238 16.5624 11.3864 16.4511 11.4958C16.3397 11.6052 16.1887 11.6667 16.0312 11.6667H13.6562C13.4988 11.6667 13.3478 11.6052 13.2364 11.4958C13.1251 11.3864 13.0625 11.238 13.0625 11.0833C13.0625 10.9286 13.1251 10.7802 13.2364 10.6709C13.3478 10.5615 13.4988 10.5 13.6562 10.5Z"
            fill="currentColor" />
        </svg>;
    }
  };

  const formatCurrency = (amount: number, currency: string): string => {
    if (currency.toLowerCase() === 'adc') {
      return `ADC ${amount.toLocaleString(lang, { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`.toString().replace('.00', '').replace('-', '');
    }
    return `${currency} ${amount.toLocaleString(lang, { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`.toString().replace('.00', '').replace('-', '');
  };

  const buildProfileView = (details: PaymentDetails | null, methodType: string | null) => {
    if (!details || !methodType) return null;
    switch (methodType) {
      case 'PaymentMethod.mobile_money':
        return (
          <div className={styles.profileItem}>
            <div className={styles.profileItemRight}>
              <span className={styles.profileValue}>
                {details.phone || t('error_text')}
              </span>
              <svg className={styles.chevron} xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="currentColor">
                <path d="M10 6L8.59 7.41 13.17 12l-4.58 4.59L10 18l6-6z" />
              </svg>
            </div>
          </div>
        );

      case 'PaymentMethod.private_account':
        return (
          <div className={styles.profileItem}>
            <div className={styles.profileItemRight}>
              <span className={styles.profileValue}>
                {t('private_account')}
              </span>
              <svg className={styles.infoIcon} xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="currentColor">
                <path d="M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm1 15h-2v-6h2v6zm0-8h-2V7h2v2z" />
              </svg>
            </div>
          </div>
        );

      case 'PaymentMethod.e_naira':
        return (
          <div className={styles.profileItem}>
            <div className={styles.profileItemRight}>
              <span className={styles.profileValue}>
                {t('e_naira_text')}
              </span>
              <svg className={styles.infoIcon} xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="currentColor">
                <path d="M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm1 15h-2v-6h2v6zm0-8h-2V7h2v2z" />
              </svg>
            </div>
          </div>
        );

      case 'PaymentMethod.direct_debit':
        return (
          <div className={styles.profileItem}>
            <div className={styles.profileItemRight}>
              <span className={styles.profileValue}>
                {t('direct_debit_text')}
              </span>
              <svg className={styles.infoIcon} xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="currentColor">
                <path d="M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm1 15h-2v-6h2v6zm0-8h-2V7h2v2z" />
              </svg>
            </div>
          </div>
        );

      case 'PaymentMethod.ussd':
        return (
          <div className={styles.profileItem}>
            <div className={styles.profileItemRight}>
              <span className={styles.profileValue}>
                {details.bankName || t('error_text')}
              </span>
              <svg className={styles.infoIcon} xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="currentColor">
                <path d="M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm1 15h-2v-6h2v6zm0-8h-2V7h2v2z" />
              </svg>
            </div>
          </div>
        );

      case 'PaymentMethod.opay':
        return (
          <div className={styles.profileItem}>
            <div className={styles.profileItemRight}>
              <span className={styles.profileValue}>
                {t('opay_text')}
              </span>
              <svg className={styles.infoIcon} xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="currentColor">
                <path d="M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm1 15h-2v-6h2v6zm0-8h-2V7h2v2z" />
              </svg>
            </div>
          </div>
        );

      case 'PaymentMethod.bank_transfer':
        return (
          <div className={styles.profileItem}>
            <div className={styles.profileItemRight}>
              <div className={styles.bankDetails}>
                <div className={styles.bankDetailRow}>
                  {details.fullname || t('error_text')}
                </div>
                <div className={styles.bankDetailRow}>
                  {details.accountNumber || t('error_text')}
                </div>
                <div className={styles.bankDetailRow}>
                  {details.bankName || t('error_text')}
                </div>
              </div>
            </div>
          </div>
        );

      default:
        return (
          <div className={styles.profileItem}>
            <div className={styles.profileItemRight}>
              <span className={styles.profileValue}>
                {t('error_text')}
              </span>
            </div>
          </div>
        );
    }
  };

  const formatDate = (dateString: string): string => {
    const date = new Date(dateString);
    return date.toLocaleDateString(lang, {
      year: 'numeric',
      month: 'short',
      day: 'numeric',
      hour: '2-digit',
      minute: '2-digit'
    });
  };

  if (!currentTransaction) {
    return (
      <Scaffold bodyClassName={styles.body} appBar={<Header title={t('transaction_text')} theme={theme} onBack={goBack} position="static" />}>
        <div className={styles.innerBody}>
          {failed
            ? <ErrorView text={t('error_occurred')} buttonText={t('try_again')} onButtonClick={() => void fetchTransactionFromDB()} />
            : <PageLoading card rows={3} onRetry={() => { reading.current = false; void fetchTransactionFromDB(); }} />}
        </div>
      </Scaffold>
    );
  }

  const senderCurrency = currentTransaction.paymentProfileSenderDetails?.paymentWalletDetails.paymentWalletCurrency || '';
  const receiverCurrency = currentTransaction.paymentProfileReceiverDetails?.paymentWalletDetails.paymentWalletCurrency || '';

  const senderMethod = currentTransaction.paymentProfileSenderDetails?.paymentMethodDetails.paymentMethodChecker || '';
  const receiverMethod = currentTransaction.paymentProfileReceiverDetails?.paymentMethodDetails.paymentMethodChecker || '';

  const getMethod = (transactionType: string | undefined | null): string | null => {
    switch (transactionType) {
      case 'TransactionType.top_up':
        return senderMethod;
      case 'TransactionType.buy_in':
        return senderMethod;
      case 'TransactionType.academix':
        return null;
      case 'TransactionType.airtime':
        return null;
      case 'TransactionType.withdraw':
        return receiverMethod;
      case 'TransactionType.payment':
        return null;
      case 'TransactionType.none':
        return null;
      case 'TransactionType.participation':
        return senderMethod;
      default:
        return null;
    }
  };

  const paymentDetails = (transactionType: string | undefined | null): PaymentDetails | null => {
    switch (transactionType) {
      case 'TransactionType.quiz':
        return null;
      case 'TransactionType.academix':
        return null;
      case 'TransactionType.airtime':
        return null;
      case 'TransactionType.withdraw':
        return currentTransaction.paymentProfileReceiverDetails?.userDetails.paymentDetails ?? null;
      case 'TransactionType.top_up':
        return currentTransaction.paymentProfileSenderDetails?.userDetails.paymentDetails ?? null;
      case 'TransactionType.buy_in':
        return currentTransaction.paymentProfileSenderDetails?.userDetails.paymentDetails ?? null;
      case 'TransactionType.payment':
        return null;
      case 'TransactionType.none':
        return null;
      case 'TransactionType.participation':
        return null;
      default:
        return null;
    }
  };


  // The status that tells the person what happened, as the list row reads it.
  const mainStatus =
    currentTransaction.transactionType === 'TransactionType.top_up' || currentTransaction.transactionType === 'TransactionType.buy_in'
      ? currentTransaction.transactionSenderStatus
      : currentTransaction.transactionReceiverStatus;
  const chipTone = (status: string | null | undefined) =>
    status === 'TransactionStatus.success' ? styles.chipDone
      : status === 'TransactionStatus.failed' ? styles.chipFailed
        : status === 'TransactionStatus.pending' ? styles.chipPending
          : styles.chipQuiet;
  const stepTone = (status: string | null | undefined) =>
    status === 'TransactionStatus.success' ? styles.stepDone
      : status === 'TransactionStatus.failed' ? styles.stepFailed
        : status === 'TransactionStatus.pending' ? styles.stepPending
          : styles.stepQuiet;
  const rate = currentTransaction.transactionSenderRate;
  const rateLine = senderCurrency && receiverCurrency && senderCurrency !== receiverCurrency && rate
    ? t('vtx_rate_line', { from: senderCurrency, rate: String(Number(rate.toFixed(4))), to: receiverCurrency.toLowerCase() === 'adc' ? t('vtx_coins') : receiverCurrency })
    : null;

  // The account in full (owner, 21 Dec): the row shows a short form; a tap opens every detail with
  // a Copy beside the number.
  const accountDetails = paymentDetails(currentTransaction.transactionType);
  const openAccount = () => {
    const d = accountDetails;
    const method = getPaymentMethodName(getMethod(currentTransaction.transactionType));
    const rows: [string, string | null | undefined, boolean][] = [
      [t('method_text'), method, false],
      [t('vtx_name'), d?.fullname || currentTransaction.paymentProfileSenderDetails?.userDetails.usersNames, false],
      [t('vtx_number'), d?.accountNumber || d?.phone, true],
      [t('vtx_bank'), d?.bankName || d?.network, false],
      [t('vtx_email'), d?.email, false],
    ];
    accountDialog.open(
      <dl className={styles.accountList}>
        {rows.filter(([, v]) => !!v).map(([label, value, copyable]) => (
          <div key={label} className={styles.row}>
            <dt>{label}</dt>
            <dd className={copyable ? styles.reference : undefined}>
              <span>{value}</span>
              {copyable && <button type="button" className={styles.copy} onClick={() => copy(String(value))}>{t('vtx_copy')}</button>}
            </dd>
          </div>
        ))}
      </dl>
    );
  };

  // A transaction in words (ACADEMIX_PLAN 5.4b, 21 Dec): what it was and its status in a word, the
  // amount, the two steps (payment taken, money received) each with its status, the figures with the
  // rate written out, then where it went and its reference (copyable). It showed red capitals
  // ("FAILED") between two red crosses, and the method in capitals.
  return (
    <Scaffold
      bodyClassName={styles.body}
      appBar={<Header
        position="static"
        title={t('transaction_text')}
        theme={theme}
        onBack={goBack}
        actions={[
          {
            key: 'refresh',
            icon: <RefreshIcon />,
            onClick: () => { if (currentTransaction) refreshTransaction(currentTransaction); },
            loading: isRefreshing,
            ariaLabel: t('refresh') || 'Refresh',
          },
        ]}
      />}
    >

      <div className={styles.innerBody}>
        <section className={styles.summary}>
          <span className={styles.summaryIcon} aria-hidden="true">{getTransactionIcon(currentTransaction.transactionType)}</span>
          <h2 className={styles.summaryTitle}>{getTransactionTypeText(currentTransaction.transactionType)}</h2>
          <p className={styles.summaryAmount}>
            {formatCurrency(currentTransaction.transactionSenderAmount, senderCurrency)}
          </p>
          {senderCurrency !== receiverCurrency && (
            <p className={styles.summaryOther}>{t(currentTransaction.transactionReceiverStatus === 'TransactionStatus.success' ? 'vtx_becomes' : 'vtx_for', { amount: formatCurrency(currentTransaction.transactionReceiverAmount, receiverCurrency) })}</p>
          )}
          <span className={`${styles.chip} ${chipTone(mainStatus)}`}>{currentTransaction?.transactionType === 'TransactionType.quiz' && mainStatus === 'TransactionStatus.failed' ? t('tx_status_returned') : getTransactionStatus(mainStatus)}</span>
        </section>

        <section className={styles.card} aria-labelledby="vtx-steps">
          <h3 id="vtx-steps" className={styles.cardTitle}>{t('vtx_steps_title')}</h3>
          <ol className={styles.steps}>
            <li className={`${styles.step} ${stepTone(currentTransaction.transactionSenderStatus)}`}>
              <span className={styles.stepDot} aria-hidden="true" />
              <span className={styles.stepName}>{t('vtx_step_paid')}</span>
              <span className={styles.stepStatus}>{getTransactionStatus(currentTransaction.transactionSenderStatus)}</span>
            </li>
            <li className={`${styles.step} ${stepTone(currentTransaction.transactionReceiverStatus)}`}>
              <span className={styles.stepDot} aria-hidden="true" />
              <span className={styles.stepName}>{t('vtx_step_received')}</span>
              <span className={styles.stepStatus}>{getTransactionStatus(currentTransaction.transactionReceiverStatus)}</span>
            </li>
          </ol>
        </section>

        <section className={styles.card} aria-labelledby="vtx-figures">
          <h3 id="vtx-figures" className={styles.cardTitle}>{t('vtx_figures_title')}</h3>
          <dl className={styles.rows}>
            <div className={styles.row}><dt>{t(currentTransaction.transactionSenderStatus === 'TransactionStatus.success' ? 'vtx_paid' : 'vtx_amount')}</dt><dd>{formatCurrency(currentTransaction.transactionSenderAmount, senderCurrency)}</dd></div>
            <div className={styles.row}><dt>{t(currentTransaction.transactionReceiverStatus === 'TransactionStatus.success' ? 'vtx_received' : 'vtx_to_receive')}</dt><dd>{formatCurrency(currentTransaction.transactionReceiverAmount, receiverCurrency)}</dd></div>
            {rateLine && <div className={styles.row}><dt>{t('rate_text')}</dt><dd>{rateLine}</dd></div>}
            <div className={styles.row}><dt>{t('fee_text')}</dt><dd>{formatCurrency(currentTransaction.transactionFee, senderCurrency)}</dd></div>
          </dl>
        </section>

        <section className={styles.card} aria-labelledby="vtx-details">
          <h3 id="vtx-details" className={styles.cardTitle}>{t('details_text')}</h3>
          <dl className={styles.rows}>
            {buildProfileView(paymentDetails(currentTransaction.transactionType), getMethod(currentTransaction.transactionType)) && (
              <div className={styles.row}>
                <dt>{t('vtx_account')}</dt>
                <dd>
                  <button type="button" className={styles.accountButton} onClick={openAccount} aria-label={t('vtx_account_open')}>
                    {buildProfileView(paymentDetails(currentTransaction.transactionType), getMethod(currentTransaction.transactionType))}
                  </button>
                </dd>
              </div>
            )}
            <div className={styles.row}>
              <dt>{t('method_text')}</dt>
              <dd>{getPaymentMethodName(currentTransaction.transactionType === 'TransactionType.withdraw' ? receiverMethod : senderMethod)}</dd>
            </div>
            <div className={styles.row}>
              <dt>{t('reference_text')}</dt>
              <dd className={styles.reference}>
                <span>{currentTransaction.transactionSenderReference}</span>
                <button type="button" className={styles.copy} onClick={() => copy(currentTransaction.transactionSenderReference)}>
                  {t('vtx_copy')}
                </button>
              </dd>
            </div>
            <div className={styles.row}><dt>{t('date_text')}</dt><dd>{formatDate(currentTransaction.transactionCreatedAt)}</dd></div>
          </dl>
        </section>

        {currentTransaction.poolsId && (
          <button
            type="button"
            onClick={() => nav.push('quiz_result_page', { poolsId: currentTransaction.poolsId })}
            className={styles.poolButton}
          >
            {t('vtx_see_quiz')}
          </button>
        )}
      </div>

      <ToastComponent />
      <accountDialog.DialogViewer
        historyRoute="view-transaction-account"
        title={t('vtx_account')}
        buttons={[{ text: t('close_text'), variant: 'secondary', onClick: () => accountDialog.close() }]}
        showCancel={false}
        closeOnBackdrop={true}
        layoutProp={{ ...dialogLayout, margin: '16px 16px' }}
      />
      <successDialog.DialogViewer
        historyRoute="view-transaction-done"
        title={t('success_text')}
        buttons={[
          {
            text: t('ok_text'),
            variant: 'primary',
            onClick: () => successDialog.close()
          }
        ]}
        showCancel={false}
        closeOnBackdrop={true}
        layoutProp={{ ...dialogLayout, margin: '16px 16px' }}
      />
    </Scaffold>
  );
}