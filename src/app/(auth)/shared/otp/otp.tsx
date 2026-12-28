'use client';

import { useEffect, useState } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useNav } from '@academix-admin/navigation-stack';
import { useLanguage } from '@/context/LanguageContext';
import AuthShell, { AuthHeading, AuthPinField, authStyles } from '@/components/AuthShell/AuthShell';
import { useAwaitableRouter } from '@/hooks/useAwaitableRouter';
import { countdown, type OtpChannel, type OtpRequest } from './otp-service';
import { useOtpModel, type CodeState } from './useOtpModel';
import styles from './otp.module.css';

interface OtpProps {
  verificationType: OtpChannel;
  verificationValue: string;
  names?: string;
  verificationRequest: OtpRequest;
}

const HELP: Record<CodeState, string> = {
  idle: 'otp_help',
  checking: 'otp_checking',
  wrong: 'incorrect_code',
  regionBlocked: 'region_blocked',
  failed: 'network_error',
  resent: 'otp_resent',
  resendFailed: 'resend_failed',
  tooSoon: 'otp_too_soon',
};

const BAD: CodeState[] = ['wrong', 'regionBlocked', 'failed', 'resendFailed', 'tooSoon'];

/**
 * The code screen (ACADEMIX_PLAN 5.4 pairs E4 and E5, the app's UserOtpScreen), for sign-up and
 * recovery: six boxes checked as soon as they are full, a resend after the countdown, and for a
 * sign-up "Log in instead" (D14: an address that already has an account never gets a code; its owner
 * gets an email instead).
 */
export default function Otp({ verificationType, verificationValue, verificationRequest, names }: OtpProps) {
  const { t, tNode, lang } = useLanguage();
  const nav = useNav();
  const isTop = nav.isTop();
  const router = useRouter();
  const { replaceAndWait } = useAwaitableRouter();
  const model = useOtpModel(verificationRequest, verificationType, verificationValue, lang);
  const [canGoBack, setCanGoBack] = useState(false);

  useEffect(() => {
    setCanGoBack(window.history.length > 1);
  }, []);

  useEffect(() => {
    if (model.expired && isTop) nav.popToRoot();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [model.expired, isTop]);

  const handleChange = async (value: string) => {
    const outcome = await model.enter(value);
    if (!outcome) return;
    if (outcome.kind === 'reset') {
      await nav.pushAndPopUntil('reset_password', (entry) => entry.key === 'login', { names });
    } else if (outcome.kind === 'restart') {
      await nav.popToRoot();
    } else {
      nav.dispose();
      const moved = await replaceAndWait('/main');
      if (!moved.success) router.replace('/main');
    }
  };

  const status = model.state === 'resent' ? 'valid' : BAD.includes(model.state) ? 'error' : 'default';

  return (
    <AuthShell showBack={canGoBack} onBack={() => nav.pop()} busy={model.checking || model.resending}>
      <AuthHeading
        title={t('otp_title')}
        subtitle={tNode('otp_subtitle', { value: <strong>{verificationValue}</strong> })}
      />

      <form className={authStyles.form} onSubmit={(e) => e.preventDefault()}>
        <AuthPinField
          id="code"
          label={t('otp_code_label')}
          value={model.code}
          onChange={handleChange}
          maskable={false}
          autoFocus
          status={status}
          helperText={t(HELP[model.state])}
          // Not disabled while checking: that would drop focus, and Backspace after a wrong code
          // (PinInput clears the boxes) would go nowhere. The model ignores a second check.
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

        {verificationRequest === 'SignUp' && (
          <p className={authStyles.footer}>
            {t('have_account')}
            <Link className={authStyles.linkButton} href="/login">{t('otp_log_in_instead')}</Link>
          </p>
        )}
      </form>
    </AuthShell>
  );
}
