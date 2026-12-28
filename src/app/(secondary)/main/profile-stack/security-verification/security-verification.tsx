'use client';

import { useState } from 'react';
import { RadioGroup } from '@academix-admin/forms';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { useNav } from '@academix-admin/navigation-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { useOtp } from '@/lib/stacks/otp-stack';
import { AuthChoiceLabel, authChoiceClasses } from '@/components/AuthShell/AuthShell';
import { MailIcon, PhoneIcon } from '@/components/Icons/Icons';
import cols from '@/styles/page-columns.module.css';
import { resendCode, sendRefusal, type SendRefusal } from '../../../../(auth)/shared/otp/otp-service';
import { PictureCard } from '../../payment-stack/pay-flow/pay-card';
import SecurityFrame from '../security-shared/SecurityFrame';
import styles from '../security-shared/security.module.css';

type Channel = 'Email' | 'Phone';
const SAID: Record<SendRefusal, string> = { soon: 'otp_too_soon', phone: 'sec_no_texts', failed: 'sec_send_failed' };

/**
 * Check it is you (owner, 28 Dec 2026): before a PIN or password changes, a 6-digit code goes to the account's email or phone. With only
 * one of them there is nothing to choose, so it says where the code goes. Every refusal gives its reason. A PIN can be created from any
 * tab: it opens there and goes back there. The app's SecurityVerifyScreen is the same.
 */
export default function SecurityVerification({ request, isNew }: { request: 'Pin' | 'Password'; isNew?: boolean }) {
  const { t, tNode } = useLanguage();
  const nav = useNav();
  const title = t(request === 'Password' ? 'sec_change_password' : isNew ? 'sec_create_pin' : 'sec_change_pin');
  nav.title(title);
  const { userData } = useUserData();
  const { otpTimer$ } = useOtp();
  const to = { Email: userData?.usersEmail || '', Phone: userData?.usersPhone || '' };
  const ways = (['Email', 'Phone'] as const).filter((c) => to[c]);
  const [picked, setPicked] = useState<Channel | null>(null);
  const [no, setNo] = useState<SendRefusal | null>(null);
  const [busy, setBusy] = useState(false);
  const channel = picked ?? ways[0];

  const send = async () => {
    if (!channel || busy) return;
    setBusy(true); setNo(null);
    const said = await resendCode('Recovery', channel === 'Email' ? 'UserLoginType.email' : 'UserLoginType.phone', to[channel]);
    setBusy(false);
    if (said.kind === 'failed') { console.error('send code', said.error); setNo(sendRefusal(said.error)); return; }
    otpTimer$.start(300);
    void nav.pushAndPopUntil('security_otp', (e) => (request === 'Pin' ? e.key !== 'security_verification' : e.key === 'security_page'), { request, verification: channel, isNew: isNew ?? false, value: to[channel] });
  };

  return (
    <SecurityFrame title={title} onBack={() => nav.pop()} busy={busy} wide>
      <div className={cols.cols}>
        <div className={cols.lead}>
          <PictureCard scene="tech" live>
            <div className={styles.lock}><h2>{t('sec_check_title')}</h2><p>{ways.length === 1 ? tNode('sec_check_one', { value: <b className={styles.to}>{to[ways[0]]}</b> }) : t('sec_check_note')}</p></div>
          </PictureCard>
        </div>
        <form className={`${cols.rest} ${styles.ways}`} onSubmit={(e) => { e.preventDefault(); void send(); }}>
          {ways.length > 1 && <h2 id="sec-where">{t('sec_check_where')}</h2>}
          {ways.length > 1 && (
            <RadioGroup
              name="verification" value={channel} onChange={(v) => { setNo(null); setPicked(v as Channel); }} classNames={authChoiceClasses}
              options={ways.map((c) => ({ value: c, label: <AuthChoiceLabel icon={c === 'Email' ? <MailIcon /> : <PhoneIcon />} title={t(c === 'Email' ? 'sec_by_email' : 'sec_by_phone')} detail={to[c]} /> }))}
            />
          )}
          {userData && !ways.length && <p className={styles.no}>{t('sec_no_address')}</p>}
          {no && <p className={styles.no} role="alert">{t(SAID[no])}</p>}
          <button type="submit" hidden aria-hidden="true" tabIndex={-1} />
        </form>
      </div>
      <FloatingActionSpacer />
      {userData && !ways.length
        ? <FloatingAction label={t('edit_profile')} onClick={() => void nav.push('edit_profile')} align="center" wide />
        : <FloatingAction label={t('sec_send_code')} onClick={() => void send()} disabled={!channel} loading={busy} align="center" wide />}
    </SecurityFrame>
  );
}
