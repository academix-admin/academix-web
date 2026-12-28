import { useCallback, useEffect, useState } from 'react';
import { useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { useDemandState } from '@academix-admin/state-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { useUserBalance } from '@/lib/stacks/user-balance-stack';
import { useOpen } from '@/lib/stacks/open-stack';
import { usePlayCredit } from '@/lib/stacks/play-credit-stack';
import { userBalanceSubscriptionManager, type UserBalanceChangeEvent } from '@/lib/managers/UserBalanceManager';
import { supabaseBrowser } from '@/lib/supabase/client';
import { UserBalanceModel } from '@/models/user-balance';
import { useWaitedTooLong } from '@/hooks/use-component-state';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import FeedScene from '@/components/FeedScene/FeedScene';
import { ChevronRightIcon } from '@/components/Icons/Icons';
import styles from './payment-page.module.css';

const HIDDEN = '•••••';

/** What you have, and the two things people come for. Live by Realtime, read again when the page is back in front; never on a timer. */
export default function MoneyCard() {
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  const open = useOpen();
  const me = userData?.usersId;
  const [shownBy, , setShownBy] = useDemandState<Record<string, boolean>>({}, { key: 'balance-visibility', persist: true, scope: 'global' });
  const shown = me ? shownBy[me] ?? true : true;
  const [balance, demand, setBalance] = useUserBalance(lang);
  const { summary: credit, load: loadCredit, reload: reloadCredit } = usePlayCredit(lang);
  const [failed, setFailed] = useState(false);
  const late = useWaitedTooLong(!balance, failed);

  useEffect(() => {
    const changed = ({ newRecord }: UserBalanceChangeEvent) => { if (newRecord) setBalance(newRecord); };
    userBalanceSubscriptionManager.attachListener(changed);
    return () => userBalanceSubscriptionManager.removeListener(changed);
  }, [setBalance]);

  const read = useCallback(async () => {
    if (!me) return;
    const { data, error } = await supabaseBrowser.rpc('get_user_balance', { p_locale: lang });
    const bad = !!error || !data || !!data.error;
    setFailed(bad);
    if (!bad) setBalance(new UserBalanceModel(data));
    userBalanceSubscriptionManager.updateSubscription(me);
  }, [me, lang, setBalance]);
  // Home may have read it already: shown at once, and read here only when nobody has.
  useEffect(() => { if (!me) return; loadCredit(); userBalanceSubscriptionManager.updateSubscription(me); demand(async () => { await read(); }); }, [me, demand, read, loadCredit]);
  usePageLifecycle(nav, { onResume: () => { void read(); reloadCredit(); } }, [read, reloadCredit]);
  useEffect(() => {
    const seen = () => { if (!document.hidden) void read(); };
    document.addEventListener('visibilitychange', seen);
    return () => document.removeEventListener('visibilitychange', seen);
  }, [read]);

  const coins = (n: number) => (shown ? n.toLocaleString(lang, { minimumFractionDigits: 2, maximumFractionDigits: 2 }) : HIDDEN);
  return (
    <section className={styles.card} aria-label={t('current_balance')}>
      <div className={styles.cardPicture} aria-hidden="true"><FeedScene scene="money" live still /></div>
      <div className={styles.cardTop}>
        <span>{t('current_balance')}</span>
        <button type="button" className={styles.eye} aria-pressed={!shown} aria-label={t(shown ? 'pm_hide' : 'pm_show')} onClick={() => me && setShownBy((was) => ({ ...was, [me]: !shown }))}>
          <svg viewBox="0 0 24 24" width="24" height="24" fill="currentColor" aria-hidden="true"><path d="M12 4.5C7 4.5 2.73 7.61 1 12c1.73 4.39 6 7.5 11 7.5s9.27-3.11 11-7.5c-1.73-4.39-6-7.5-11-7.5zM12 17c-2.76 0-5-2.24-5-5s2.24-5 5-5 5 2.24 5 5-2.24 5-5 5zm0-8c-1.66 0-3 1.34-3 3s1.34 3 3 3 3-1.34 3-3-1.34-3-3-3z" />{!shown && <path d="M3 4.3 4.3 3 21 19.7 19.7 21z" stroke="#0c2414" strokeWidth="1.5" />}</svg>
        </button>
      </div>
      {balance ? <b className={styles.coins}><CurrencySymbol size={38} />{coins(Number(balance.usersBalanceAmount))}</b>
        : failed || late ? <p className={styles.cardFailed} role="alert">{t(failed ? 'pm_failed' : 'taking_long')}<button type="button" onClick={() => void read()}>{t('try_again')}</button></p>
        : <i className={styles.coinsWait} role="status" aria-label={t('loading')} />}
      {(open.add || open.out) && <div className={styles.acts}>
        {open.add && <button type="button" className={styles.add} onClick={() => void nav.push('top_up_page')}>{t('top_up_text')}</button>}
        {open.out && <button type="button" className={styles.out} onClick={() => void nav.push('withdraw_page')}>{t('withdraw_text')}</button>}
      </div>}
      {(open.games || !!credit?.balance) && <button type="button" className={styles.credit} onClick={() => void nav.push('play_credit')}>
        <span>{t('pcr_title')}{credit?.nextExpiry && credit.balance > 0 && <small>{t('pcr_next_expiry', { date: new Date(credit.nextExpiry).toLocaleDateString(lang, { day: 'numeric', month: 'short' }) })}</small>}</span>
        <b>{credit ? <><CurrencySymbol size={17} />{coins(credit.balance)}</> : '–'}</b><ChevronRightIcon />
      </button>}
    </section>
  );
}
