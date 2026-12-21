'use client';

import { useNav } from '@academix-admin/navigation-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { useHasLoginPin } from '@/lib/stacks/login-pin-stack';
import { ComputerIcon, KeyIcon, LockIcon } from '@/components/Icons/Icons';
import ProfileMenu from '../profile-page/profile-menu/ProfileMenu';
import SecurityFrame from '../security-shared/SecurityFrame';
import styles from '../security-shared/security.module.css';

/**
 * Security (ACADEMIX_PLAN 5.4b, 21 Dec): what keeps the account safe, in two groups drawn like the
 * Profile tab. The PIN row says "Create your PIN" when there is none yet. The app's SecurityScreen is
 * the same.
 */
export default function SecurityPage() {
  const { t } = useLanguage();
  const nav = useNav();
  nav.title(t('page_title_security'));
  const { userData } = useUserData();
  const { hasPin } = useHasLoginPin(userData?.usersId);
  const noPin = hasPin === false;

  const onSelect = (id: number) => {
    if (id === 1) nav.push('security_verification', { request: 'Pin', isNew: noPin });
    if (id === 2) nav.push('security_verification', { request: 'Password' });
    if (id === 3) nav.push('device_sessions');
  };

  return (
    <SecurityFrame title={t('security_page_title')} onBack={() => nav.pop()} wide>
      <p className={styles.intro}>{t('sec_intro')}</p>
      <ProfileMenu
        flush
        title={t('sec_group_signin')}
        onSelect={onSelect}
        items={[
          { id: 1, label: noPin ? t('sec_create_pin') : t('sec_change_pin'), detail: t('sec_pin_detail'), icon: <LockIcon /> },
          { id: 2, label: t('sec_change_password'), detail: t('sec_password_detail'), icon: <KeyIcon /> },
        ]}
      />
      <ProfileMenu
        flush
        title={t('sec_group_devices')}
        onSelect={onSelect}
        items={[{ id: 3, label: t('devices_sessions'), detail: t('sec_devices_detail'), icon: <ComputerIcon /> }]}
      />
    </SecurityFrame>
  );
}
