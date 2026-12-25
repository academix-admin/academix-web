'use client';

import { useEffect, useState, useCallback, useRef } from 'react';
import { useTheme } from '@/context/ThemeContext';
import styles from './user-balance.module.css';
import { Bone, Skeleton } from '@/components/Skeleton/Skeleton';
import ErrorView from '@/components/ErrorView/ErrorView';
import { useWaitedTooLong } from '@/hooks/use-component-state';
import { useLanguage } from '@/context/LanguageContext';
import { getLastNameOrSingle, capitalize } from '@/utils/textUtils';

import { useUserData } from '@/lib/stacks/user-stack';
import { useDemandState } from '@academix-admin/state-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { UserBalanceModel } from '@/models/user-balance';
import { ComponentStateProps } from '@/hooks/use-component-state';
import { useUserBalance } from '@/lib/stacks//user-balance-stack';
import { useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { userBalanceSubscriptionManager } from '@/lib/managers/UserBalanceManager';
import { UserBalanceChangeEvent } from '@/lib/managers/UserBalanceManager';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import { usePlayCredit } from '@/lib/stacks/play-credit-stack';

export default function UserBalance({ onStateChange }: ComponentStateProps) {
  const { theme, applyTheme } = useTheme();
  const { t, lang, tNode } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();

  const [balanceVisibilityMap, , setBalanceVisibilityMap] = useDemandState<Record<string, boolean>>(
    {},
    { key: 'balance-visibility', persist: true, scope: 'global' }
  );

  const balanceVisible = userData?.usersId ? balanceVisibilityMap[userData.usersId] ?? true : true;

  const toggleBalanceVisible = () => {
    if (!userData?.usersId) return;
    setBalanceVisibilityMap(prev => ({
      ...prev,
      [userData.usersId]: !balanceVisible
    }));
  };

  const [userBalance, demandUserBalance, setUserBalance] = useUserBalance(lang);
  // 5.4i: play credit on the same card, like a second account.
  const { summary: credit, load: loadCredit, reload: reloadCredit } = usePlayCredit(lang);
  useEffect(() => { if (userData) loadCredit(); }, [userData, loadCredit]);

  // Subscribe to changes
  const handleBalanceChange = useCallback((event: UserBalanceChangeEvent) => {
    const { eventType, newRecord: userBalance, oldRecordId: usersId } = event;
    if (userBalance) {
      setUserBalance(userBalance);
    }
  }, [setUserBalance]);

  useEffect(() => {
    userBalanceSubscriptionManager.attachListener(handleBalanceChange);

    return () => {
      userBalanceSubscriptionManager.removeListener(handleBalanceChange);
    };
  }, [handleBalanceChange]);

  // The first read failed, or is taking very long: said here, with Try again (the card used to be missing).
  const [failed, setFailed] = useState(false);
  const tooLong = useWaitedTooLong(!userBalance, failed);

  useEffect(() => {
    if (!userData) return;
    demandUserBalance(async ({ get, set }) => {
      onStateChange?.('loading');
      try {
        const { data, error } = await supabaseBrowser.rpc("get_user_balance", {
          p_locale: lang,
        });

        if (error || data?.error) throw error || data.error;
        const balance = new UserBalanceModel(data);

        if (balance) {
          set(balance);
          onStateChange?.('data');
        }
        userBalanceSubscriptionManager.updateSubscription(userData.usersId);
      } catch (err) {
        console.error("[UserBalance] demand error:", err);
        setFailed(true);
        onStateChange?.('error');
      }
    });
  }, [lang, userData, demandUserBalance]);

  // No polling (owner rule): the balance is live by Realtime; it is read again when Payment comes back
  // into view or the browser tab is shown again (a missed change while away, a dropped socket).
  const reread = useCallback(async () => {
    if (!userData) return;
    const { data, error } = await supabaseBrowser.rpc('get_user_balance', { p_locale: lang });
    if (!error && data && !data.error) setUserBalance(new UserBalanceModel(data));
    else setFailed(true);
    userBalanceSubscriptionManager.updateSubscription(userData.usersId);
  }, [userData, lang, setUserBalance]);
  usePageLifecycle(nav, { onResume: () => { void reread(); reloadCredit(); } }, [reread, reloadCredit]);
  useEffect(() => {
    const onVisible = () => { if (!document.hidden) void reread(); };
    document.addEventListener('visibilitychange', onVisible);
    return () => document.removeEventListener('visibilitychange', onVisible);
  }, [reread]);

  useEffect(() => {
    if (userBalance) {
      onStateChange?.('data');
    } else {
      onStateChange?.('none');
    }
  }, [userBalance]);


  const formatBalance = (amount: number) => {
    return new Intl.NumberFormat(lang, {
      minimumFractionDigits: 2,
      maximumFractionDigits: 2
    }).format(amount);
  };

  if (!userBalance || !userData) {
    return (
      <div className={styles.experienceContainer}>
        {failed || tooLong
          ? <ErrorView text={t(failed ? 'error_occurred' : 'taking_long')} buttonText={t('try_again')} onButtonClick={() => { setFailed(false); void reread(); }} />
          : <Skeleton label={t('loading')}><Bone w={150} h={20} /><Bone h={150} r={16} /></Skeleton>}
      </div>
    );
  }

  return (
    <div className={styles.experienceContainer}>
      <h2 className={`${applyTheme(styles, 'experienceTitle')}`}>
        {t('payment_details')}
      </h2>

      {/* 5.4i (owner, 23 Dec): one compact card, two accounts. The balance large; a thin footer with play
          credit (tap for what made it up) and the holder. */}
      <div className={styles.paymentCard}>
        <div className={styles.cardHeader}>
          <span className={styles.balanceLabel}>{t('current_balance')}</span>
          <button
            className={styles.eyeButton}
            onClick={toggleBalanceVisible}
            aria-label={balanceVisible ? 'Hide balance' : 'Show balance'}
          >
            <svg
              width="24"
              height="24"
              viewBox="0 0 24 24"
              fill="none"
              xmlns="http://www.w3.org/2000/svg"
            >
              {balanceVisible ? (
                // Open eye SVG
                <path d="M12 4.5C7 4.5 2.73 7.61 1 12c1.73 4.39 6 7.5 11 7.5s9.27-3.11 11-7.5c-1.73-4.39-6-7.5-11-7.5zM12 17c-2.76 0-5-2.24-5-5s2.24-5 5-5 5 2.24 5 5-2.24 5-5 5zm0-8c-1.66 0-3 1.34-3 3s1.34 3 3 3 3-1.34 3-3-1.34-3-3-3z" fill="white" />
              ) : (
                // Closed eye SVG
                <path d="M12 7c2.76 0 5 2.24 5 5 0 .65-.13 1.26-.36 1.83l2.92 2.92c1.51-1.26 2.7-2.89 3.43-4.75-1.73-4.39-6-7.5-11-7.5-1.4 0-2.74.25-3.98.7l2.16 2.16C10.74 7.13 11.35 7 12 7zM2 4.27l2.28 2.28.46.46C3.08 8.3 1.78 10.02 1 12c1.73 4.39 6 7.5 11 7.5 1.55 0 3.03-.3 4.38-.84l.42.42L19.73 22 21 20.73 3.27 3 2 4.27zM7.53 9.8l1.55 1.55c-.05.21-.08.43-.08.65 0 1.66 1.34 3 3 3 .22 0 .44-.03.65-.08l1.55 1.55c-.67.33-1.41.53-2.2.53-2.76 0-5-2.24-5-5 0-.79.2-1.53.53-2.2zm4.31-.78l3.15 3.15.02-.16c0-1.66-1.34-3-3-3l-.17.01z" fill="white" />
              )}
            </svg>
          </button>
        </div>

        <div className={styles.balanceAmount}>
          <div className={styles.currencySymbol}>
            <CurrencySymbol size={30} color="white" />
          </div>
          <div className={styles.amount}>
            {balanceVisible ? formatBalance(userBalance.usersBalanceAmount) : '*****'}
          </div>
        </div>

        <div className={styles.cardFoot}>
          <button type="button" className={styles.creditRow} onClick={() => nav.push('play_credit')}>
            <span className={styles.creditLabel}>{t('pcr_title')}</span>
            <span className={styles.creditAmount}>
              <CurrencySymbol size={12} color="white" /> {balanceVisible ? formatBalance(credit?.balance ?? 0) : '*****'}
              <svg width="14" height="14" viewBox="0 0 24 24" aria-hidden="true"><path d="M9 6l6 6-6 6" fill="none" stroke="currentColor" strokeWidth="2.5" strokeLinecap="round" strokeLinejoin="round" /></svg>
            </span>
            {credit?.nextExpiry && credit.balance > 0 && (
              <span className={styles.creditNote}>{t('pcr_next_expiry', { date: new Date(credit.nextExpiry).toLocaleDateString(lang, { day: 'numeric', month: 'short' }) })}</span>
            )}
          </button>
          <div className={styles.holder}>
            <span className={styles.userName}>{userData.usersNames.toUpperCase()}</span>
            <span className={styles.institution}>ADC</span>
          </div>
        </div>
      </div>
    </div>
  );
}