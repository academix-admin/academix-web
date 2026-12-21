'use client';

import { useEffect } from 'react';
import { useNav } from '@academix-admin/navigation-stack';
import { useLanguage } from '@/context/LanguageContext';
import { AuthHeading, AuthPinField, authStyles } from '@/components/AuthShell/AuthShell';
import { useOtpModel, type CodeState } from '../../../../(auth)/shared/otp/useOtpModel';
import { countdown } from '../../../../(auth)/shared/otp/otp-service';
import SecurityFrame from '../security-shared/SecurityFrame';
import styles from '../security-shared/security.module.css';

interface SecurityOtpProps {
  request: 'Pin' | 'Password';
  verification: 'Email' | 'Phone';
  value: string;
  isNew: boolean;
  returnGroup: string | undefined;
}

const HELP: Record<CodeState, string> = {
  idle: 'otp_help',
  checking: 'otp_checking',
  wrong: 'incorrect_code',
  regionBlocked: 'region_blocked',
  failed: 'network_error',
  resent: 'otp_resent',
  resendFailed: 'resend_failed',
};
const BAD: CodeState[] = ['wrong', 'regionBlocked', 'failed', 'resendFailed'];

/**
 * The code (ACADEMIX_PLAN 5.4b, 21 Dec): the same screen as sign-in's recovery code, through the same
 * view model (useOtpModel, 'Recovery'), so the check, the resend countdown and the wording agree. A
 * right code opens the new PIN or password. The app's SecurityOtpScreen is the same.
 */
export default function SecurityOtp({ request, verification, value, isNew, returnGroup }: SecurityOtpProps) {
  const { t, tNode, lang } = useLanguage();
  const nav = useNav();
  nav.title(t('page_title_security_otp'));
  const isTop = nav.isTop();
  const model = useOtpModel('Recovery', verification === 'Email' ? 'UserLoginType.email' : 'UserLoginType.phone', value, lang);

  // Opened with no code on its way (a reload after the countdown's time): back to the start.
  useEffect(() => {
    if (model.expired && isTop) nav.popToRoot();
    // eslint-disable-next-line react-hooks/exhaustive-deps -- nav is stable for this page.
  }, [model.expired, isTop]);

  const onChange = async (next: string) => {
    const outcome = await model.enter(next);
    if (outcome?.kind !== 'reset') return;
    if (request === 'Pin') {
      nav.pushAndPopUntil('pin_mangement', (entry) => entry.key === (isNew && returnGroup ? 'profile_page' : 'security_page'), { isNew, returnGroup });
    } else {
      nav.pushAndPopUntil('password_management', (entry) => entry.key === 'security_page');
    }
  };

  const status = BAD.includes(model.state) ? 'error' : 'default';

  return (
    <SecurityFrame title={t('security_page_title')} onBack={() => nav.pop()} busy={model.checking || model.resending}>
      <AuthHeading title={t('otp_title')} subtitle={tNode('otp_subtitle', { value: <strong>{value}</strong> })} />
      <form className={authStyles.form} onSubmit={(e) => e.preventDefault()}>
        <AuthPinField
          id="security-code"
          label={t('otp_code_label')}
          value={model.code}
          onChange={onChange}
          maskable={false}
          autoFocus
          status={status}
          helperText={t(HELP[model.state])}
        />
        <p className={styles.resend} aria-live="polite">
          {model.remaining > 0 ? (
            t('otp_resend_in', { time: countdown(model.remaining) })
          ) : (
            <button type="button" className={authStyles.linkButton} onClick={model.resend} disabled={model.resending || model.checking}>
              {t('resend')}
            </button>
          )}
        </p>
      </form>
    </SecurityFrame>
  );
}
