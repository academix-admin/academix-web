'use client';

import { useState } from 'react';
import { RadioGroup } from '@academix-admin/forms';
import { useNav } from '@academix-admin/navigation-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { useOtp } from '@/lib/stacks/otp-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { AuthChoiceLabel, AuthHeading, authChoiceClasses, authStyles } from '@/components/AuthShell/AuthShell';
import { MailIcon, PhoneIcon } from '@/components/Icons/Icons';
import SecurityFrame from '../security-shared/SecurityFrame';
import styles from '../security-shared/security.module.css';

interface SecurityVerificationProps {
  request: 'Pin' | 'Password';
  isNew?: boolean;
}

type Channel = 'Email' | 'Phone';

/**
 * Check it's you (ACADEMIX_PLAN 5.4b, 21 Dec): before a PIN or password changes, a 6-digit code goes
 * to the account's email or phone. Chosen as cards, as sign-in's recovery; the first one is chosen
 * already. A PIN can be created from any tab: it opens there and goes back there. The app's SecurityVerifyScreen is the same.
 */
export default function SecurityVerification({ request, isNew }: SecurityVerificationProps) {
  const { t } = useLanguage();
  const nav = useNav();
  nav.title(t('page_title_security_verification'));
  const { userData } = useUserData();
  const { otpTimer$ } = useOtp();

  const email = userData?.usersEmail || '';
  const phone = userData?.usersPhone || '';
  const [channel, setChannel] = useState<Channel | null>(email ? 'Email' : phone ? 'Phone' : null);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(false);

  const title = request === 'Pin' ? (isNew ? t('sec_create_pin') : t('sec_change_pin')) : t('sec_change_password');
  const value = channel === 'Email' ? email : channel === 'Phone' ? phone : '';

  const send = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!channel || !value || loading) return;
    setLoading(true);
    setError('');
    try {
      const { error: sendError } = channel === 'Email'
        ? await supabaseBrowser.auth.resetPasswordForEmail(value)
        : await supabaseBrowser.auth.signInWithOtp({ phone: value, options: { shouldCreateUser: false } });
      if (sendError) throw sendError;
      otpTimer$.start(300);
      nav.pushAndPopUntil(
        'security_otp',
        (entry) => (request === 'Pin' ? entry.key !== 'security_verification' : entry.key === 'security_page'),
        { request, verification: channel, isNew: isNew ?? false, value },
      );
    } catch (err) {
      console.error('send code', err);
      setError(t('sec_send_failed'));
    } finally {
      setLoading(false);
    }
  };

  return (
    <SecurityFrame title={t('security_page_title')} onBack={() => nav.pop()} busy={loading}>
      <AuthHeading title={title} subtitle={t('sec_verify_subtitle')} />
      <form className={authStyles.form} onSubmit={send}>
        <RadioGroup
          name="verification"
          value={channel ?? undefined}
          onChange={(v) => { setError(''); setChannel(v as Channel); }}
          options={[
            ...(email ? [{ value: 'Email', label: <AuthChoiceLabel icon={<MailIcon />} title={t('sec_by_email')} detail={email} /> }] : []),
            ...(phone ? [{ value: 'Phone', label: <AuthChoiceLabel icon={<PhoneIcon />} title={t('sec_by_phone')} detail={phone} /> }] : []),
          ]}
          classNames={authChoiceClasses}
        />
        {error && <p className={styles.error} role="alert">{error}</p>}
        <button type="submit" className={authStyles.primary} disabled={!channel || loading}>
          {loading ? <span className={authStyles.spinner} aria-label={t('loading')} /> : t('sec_send_code')}
        </button>
      </form>
    </SecurityFrame>
  );
}
