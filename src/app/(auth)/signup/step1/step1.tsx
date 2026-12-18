'use client';

import { useEffect, useRef, useState } from 'react';
import Link from 'next/link';
import { useNav } from '@academix-admin/navigation-stack';
import { StateStack } from '@academix-admin/state-stack';
import { TextInput } from '@academix-admin/forms';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import AuthShell, { AuthHeading, AuthStepProgress, authFieldClasses, authStyles } from '@/components/AuthShell/AuthShell';
import { SocialAuthButtons } from '@/components/SocialAuthButtons';
import { useErrorDialog } from '@/hooks/useErrorDialog';
import { SIGNUP_STEPS } from '../signup-rules';
import { useSignupStep1Model } from './useSignupStep1Model';

/**
 * Sign-up step 1 (ACADEMIX_PLAN 5.4 pair E5, the app's UserSignUpStepOneScreen): name and email, or
 * Google. The view draws `useSignupStep1Model`.
 */
export default function SignUpStep1() {
  const { theme } = useTheme();
  const { t } = useLanguage();
  const nav = useNav();
  const { showError, close: closeError } = useErrorDialog();
  const model = useSignupStep1Model();
  const [canGoBack, setCanGoBack] = useState(false);
  const socialAdvanced = useRef(false);

  useEffect(() => {
    setCanGoBack(window.history.length > 1);
  }, []);

  // Social onboarding: AuthProvider prefills the provider and the verified name and email for a
  // first-time social sign-up and lands here; step 1 forwards to step 2 (no email to type or verify).
  useEffect(() => {
    if (socialAdvanced.current || !model.social || !nav.isTop()) return;
    socialAdvanced.current = true;
    model.skipStep1();
    nav.push('step2');
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [model.social]);

  const cancel = async () => {
    await nav.pop();
    nav.dispose();
    await StateStack.core.clearScope('signup_flow');
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    closeError();
    const result = await model.submit();
    if (!result) return;
    if (result.kind === 'free') nav.push('step2');
    else if (result.kind === 'failed') {
      if (result.error) console.error(result.error);
      showError(t('error_occurred'));
    }
  };

  const nameStatus = model.nameState === 'short' ? 'error' : model.nameState === 'valid' ? 'valid' : 'default';
  const emailStatus = model.emailState === 'taken' || model.emailState === 'invalid' ? 'error' : 'default';

  return (
    <AuthShell showBack={canGoBack} onBack={cancel} busy={model.busy}>
      <AuthStepProgress step={1} total={SIGNUP_STEPS} />
      <AuthHeading title={t('signup_title')} subtitle={t('signup_subtitle')} />

      <form className={authStyles.form} onSubmit={handleSubmit}>
        <TextInput
          id="fullName"
          name="fullName"
          label={t('signup_name_label')}
          hint={t('signup_name_hint')}
          value={model.fullName}
          onChange={(_, e) => model.setName(e.target.value)}
          disabled={model.busy}
          autoComplete="name"
          required
          status={nameStatus}
          helperText={model.nameState === 'short' ? t('signup_name_short') : undefined}
          classNames={authFieldClasses(nameStatus)}
        />

        <TextInput
          id="email"
          name="email"
          type="email"
          label={t('signup_email_label')}
          hint={t('signup_email_hint')}
          value={model.email}
          onChange={(_, e) => model.setEmail(e.target.value)}
          disabled={model.busy}
          autoComplete="email"
          autoCapitalize="none"
          required
          status={emailStatus}
          helperText={
            model.emailState === 'taken' ? t('signup_email_taken')
              : model.emailState === 'invalid' ? t('signup_email_invalid')
                : undefined
          }
          classNames={authFieldClasses(emailStatus)}
        />

        <button type="submit" className={authStyles.primary} disabled={!model.canContinue || model.busy}>
          {model.busy ? <span className={authStyles.spinner} aria-label={t('loading')} /> : t('continue')}
        </button>

        <div className={authStyles.divider}><span>{t('or_text')}</span></div>
        <SocialAuthButtons providers={['google']} theme={theme} disabled={model.busy} onError={showError} />

        <p className={authStyles.footer}>
          {t('have_account')}
          <Link className={authStyles.linkButton} href="/login">{t('login')}</Link>
        </p>
      </form>
    </AuthShell>
  );
}
