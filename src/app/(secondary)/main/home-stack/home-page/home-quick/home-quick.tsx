'use client';

import { useCallback, useEffect } from 'react';
import { useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { useUserBalance } from '@/lib/stacks/user-balance-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { UserBalanceModel } from '@/models/user-balance';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import { useJoinCodeIntent } from '@/lib/stacks/quiz-intent-stack';
import styles from './home-quick.module.css';

/**
 * Home's quick actions (5.4g, owner 22 Dec: "quick buttons, balance and a few other things, to make
 * home catchy"): the balance with Top up, then one tap to play, join with a code or invite friends.
 * The balance is the shared userBalance key (the Payment tab keeps it live); Home re-reads it when it
 * comes back into view.
 */
export default function HomeQuick() {
  const { t, lang } = useLanguage();
  const nav = useNav();
  const { userData } = useUserData();
  const [balance, demandBalance, setBalance] = useUserBalance(lang);
  const [, setJoinCode] = useJoinCodeIntent();

  const read = useCallback(async () => {
    const { data, error } = await supabaseBrowser.rpc('get_user_balance', { p_locale: lang });
    if (!error && data && !data.error) setBalance(new UserBalanceModel(data));
  }, [lang, setBalance]);

  useEffect(() => {
    if (!userData) return;
    demandBalance(async ({ set }) => {
      const { data, error } = await supabaseBrowser.rpc('get_user_balance', { p_locale: lang });
      if (!error && data && !data.error) set(new UserBalanceModel(data));
    });
  }, [userData, demandBalance, lang]);
  usePageLifecycle(nav, { onResume: () => { if (userData) void read(); } }, [read, userData]);

  const go = async (group: string, then?: (stack: Awaited<ReturnType<typeof nav.goToGroupId>>) => void) => {
    const stack = await nav.goToGroupId(group);
    then?.(stack);
  };

  const amount = balance ? Number(balance.usersBalanceAmount).toLocaleString(lang, { maximumFractionDigits: 2 }) : '–';

  return (
    <section className={styles.quick} aria-label={t('hq_label')}>
      <div className={styles.balance}>
        <button type="button" className={styles.balanceMain} onClick={() => void go('payment-stack')}>
          <span className={styles.balanceLabel}>{t('hq_balance')}</span>
          <span className={styles.balanceAmount}><CurrencySymbol /> {amount}</span>
        </button>
        <button type="button" className={styles.topUp} onClick={() => void go('payment-stack', (s) => s.push('top_up_page'))}>
          {t('hq_top_up')}
        </button>
      </div>
      <div className={styles.tiles}>
        <button type="button" className={styles.tile} onClick={() => void go('quiz-stack')}>
          <span className={styles.icon} aria-hidden="true">
            <svg width="22" height="22" viewBox="0 0 24 24"><path d="M8 5.5v13l10.5-6.5z" fill="currentColor" /></svg>
          </span>
          <span className={styles.tileLabel}>{t('hq_play')}</span>
        </button>
        <button type="button" className={styles.tile} onClick={() => { setJoinCode(true); void go('quiz-stack'); }}>
          <span className={styles.icon} aria-hidden="true">
            <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round"><rect x="4" y="4" width="6" height="6" rx="1" /><rect x="14" y="4" width="6" height="6" rx="1" /><rect x="4" y="14" width="6" height="6" rx="1" /><path d="M14 14h2v2h-2zM18 18h2v2h-2zM14 18h2M18 14h2" /></svg>
          </span>
          <span className={styles.tileLabel}>{t('hq_join_code')}</span>
        </button>
        <button type="button" className={styles.tile} onClick={() => void go('rewards-stack')}>
          <span className={styles.icon} aria-hidden="true">
            <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round"><circle cx="9" cy="8" r="3.5" /><path d="M3 19c0-3.3 2.7-5.5 6-5.5s6 2.2 6 5.5M17 8v6M14 11h6" /></svg>
          </span>
          <span className={styles.tileLabel}>{t('hq_invite')}</span>
        </button>
      </div>
    </section>
  );
}
