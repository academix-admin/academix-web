'use client';

import { Avatar as PersonAvatar } from '@academix-admin/avatar';
import { BellIcon } from '@/components/HeaderIcons/HeaderIcons';
import { useCallback, useEffect } from 'react';
import { useUnread } from '@/lib/stacks/notices-stack';
import { useIsTop, usePageLifecycle } from '@academix-admin/navigation-stack';
import { useUserBalance } from '@/lib/stacks/user-balance-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { UserBalanceModel } from '@/models/user-balance';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import styles from './home-title.module.css';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { getLastNameOrSingle, capitalize } from '@/utils/textUtils';
import { ComponentStateProps } from '@/hooks/use-component-state';
import { useNav } from "@academix-admin/navigation-stack";
import { Header } from '@academix-admin/header';

export default function HomeTitle({ onStateChange }: ComponentStateProps) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const nav = useNav();
  // The balance, small in the header (owner, 22 Dec); the shared userBalance key the Payment tab keeps
  // live, re-read when Home comes back into view.
  const [balance, demandBalance, setBalance] = useUserBalance(lang);
  useEffect(() => {
    if (!userData) return;
    demandBalance(async ({ set }) => {
      const { data, error } = await supabaseBrowser.rpc('get_user_balance', { p_locale: lang });
      if (!error && data && !data.error) set(new UserBalanceModel(data));
    });
  }, [userData, demandBalance, lang]);
  const reread = useCallback(async () => {
    const { data, error } = await supabaseBrowser.rpc('get_user_balance', { p_locale: lang });
    if (!error && data && !data.error) setBalance(new UserBalanceModel(data));
  }, [lang, setBalance]);
  // The bell's count: read when Home shows, and again whenever it is back in front.
  const { count: unread, reload: rereadUnread } = useUnread();
  const isTop = useIsTop();
  useEffect(() => { if (userData && isTop) void rereadUnread(); }, [userData, isTop, rereadUnread]);
  usePageLifecycle(nav, { onResume: () => { if (userData) { void reread(); void rereadUnread(); } } }, [reread, rereadUnread, userData]);

// ✅ After
useEffect(() => {
  onStateChange?.("loading"); // first mark as loading

  if (!userData) {
    onStateChange?.("none");
    return;
  }

  onStateChange?.("data");
}, [userData]);

  const handleNotification = () => {
    // Handle notification click, e.g., navigate to notifications page
    nav.push("notification_page");
  }


  if(!userData)return null;

  return (
    <Header
      variant="title"
      theme={theme}
      title={capitalize(getLastNameOrSingle(userData.usersNames))}
      description={t('welcome_back')}
      // Owner, 22 Dec: the bell, the balance and your picture on one centred line with your name.
      classNames={{ content: styles.headerRow }}
      actions={[
        {
          icon: <BellIcon />,
          onClick: handleNotification,
          ariaLabel: unread ? t('nt_bell', { n: String(unread) }) : t('hq_notifications'),
          badge: unread ? (unread > 9 ? '9+' : String(unread)) : undefined,
        },
      ]}
      rightContent={
        <span className={styles.end}>
          <button type="button" className={styles.balance} onClick={() => void nav.goToGroupId('payment-stack')} aria-label={t('hq_balance')}>
            <CurrencySymbol /> {balance ? Number(balance.usersBalanceAmount).toLocaleString(lang, { maximumFractionDigits: 2 }) : '–'}
          </button>
          <button type="button" className={styles.avatar} onClick={() => void nav.goToGroupId('profile-stack')} aria-label={t('hq_profile')}>
            <PersonAvatar src={userData.usersImage} name={userData.usersNames} size={40} alt="" />
          </button>
        </span>
      }
    />
  );
}