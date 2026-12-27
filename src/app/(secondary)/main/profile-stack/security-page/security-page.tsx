import { useNav } from '@academix-admin/navigation-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { useHasLoginPin } from '@/lib/stacks/login-pin-stack';
import { useDeviceSessions } from '@/lib/stacks/device-sessions-stack';
import { ComputerIcon, KeyIcon, LockIcon, MailIcon } from '@/components/Icons/Icons';
import cols from '@/styles/page-columns.module.css';
import { PictureCard } from '../../payment-stack/pay-flow/pay-card';
import ProfileMenu from '../profile-page/profile-menu/ProfileMenu';
import SecurityFrame from '../security-shared/SecurityFrame';
import styles from '../security-shared/security.module.css';

/**
 * Security (owner, 27 Dec 2026): whether the PIN is on and in how many places the account is open, said on one card, with Create your
 * PIN there while there is none; then what can be changed. The app's SecurityScreen is the same.
 */
export default function SecurityPage() {
  const { t } = useLanguage();
  const nav = useNav();
  nav.title(t('page_title_security'));
  const { userData } = useUserData();
  const { hasPin } = useHasLoginPin(userData?.usersId);
  const { state: { sessions } } = useDeviceSessions();
  const places = sessions?.length ?? 0;
  const open = places > 1 ? t('sec_open_places', { n: places }) : places ? t('sec_open_here') : '';
  const setPin = () => void nav.push('security_verification', { request: 'Pin', isNew: hasPin === false });

  const go = { pin: setPin, password: () => void nav.push('security_verification', { request: 'Password' }), devices: () => void nav.push('device_sessions'), codes: () => void nav.push('edit_profile') };
  const onSelect = (id: keyof typeof go) => go[id]();
  const codes = [userData?.usersEmail, userData?.usersPhone].filter(Boolean).join(', ');
  return (
    <SecurityFrame title={t('security_page_title')} onBack={() => nav.pop()} wide>
      <div className={cols.cols}>
        <div className={cols.lead}>
          <PictureCard scene="tech" live>
            <div className={styles.lock} role="status">
              <h2>{t(hasPin === null ? 'sec_card_wait' : hasPin ? 'sec_card_on' : 'sec_card_off')}</h2>
              {hasPin !== null && <p>{t(hasPin ? 'sec_card_on_note' : 'sec_card_off_note')}</p>}
              {hasPin === false ? <button type="button" onClick={setPin}>{t('sec_create_pin')}</button> : open && <span>{open}</span>}
            </div>
          </PictureCard>
        </div>
        <div className={cols.rest}>
          <ProfileMenu
            flush
            title={t('sec_group_signin')}
            onSelect={onSelect}
            items={[
              // With no PIN yet, creating it is the card's button, not a second row saying the same.
              ...(hasPin === false ? [] : [{ id: 'pin' as const, label: t('sec_change_pin'), detail: t('sec_pin_detail'), icon: <LockIcon /> }]),
              { id: 'password' as const, label: t('sec_change_password'), detail: t('sec_password_detail'), icon: <KeyIcon /> },
              ...(codes ? [{ id: 'codes' as const, label: t('sec_codes'), detail: codes, icon: <MailIcon /> }] : []),
            ]}
          />
          <ProfileMenu
            flush
            title={t('sec_group_devices')}
            onSelect={onSelect}
            items={[{ id: 'devices', label: t('devices_sessions'), detail: t('sec_devices_detail'), value: places ? String(places) : undefined, icon: <ComputerIcon /> }]}
          />
        </div>
      </div>
    </SecurityFrame>
  );
}
