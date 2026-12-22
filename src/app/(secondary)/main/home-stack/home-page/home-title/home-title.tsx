'use client';

import { BellIcon } from '@/components/HeaderIcons/HeaderIcons';
import { useCallback, useEffect } from 'react';
import Image from 'next/image';
import { usePageLifecycle } from '@academix-admin/navigation-stack';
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
  usePageLifecycle(nav, { onResume: () => { if (userData) void reread(); } }, [reread, userData]);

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
          ariaLabel: t('hq_notifications'),
        },
      ]}
      rightContent={
        <span className={styles.end}>
          <button type="button" className={styles.balance} onClick={() => void nav.goToGroupId('payment-stack')} aria-label={t('hq_balance')}>
            <CurrencySymbol /> {balance ? Number(balance.usersBalanceAmount).toLocaleString(lang, { maximumFractionDigits: 2 }) : '–'}
          </button>
          <button type="button" className={styles.avatar} onClick={() => void nav.goToGroupId('profile-stack')} aria-label={t('hq_profile')}>
            {userData.usersImage ? (
              <Image src={userData.usersImage} alt="" width={40} height={40} className={styles.avatarImg} />
            ) : (
              <span aria-hidden="true">{(userData.usersNames || '?').trim().split(/\s+/).slice(0, 2).map((w) => w[0]?.toUpperCase() ?? '').join('')}</span>
            )}
          </button>
        </span>
      }
    />
  );
}