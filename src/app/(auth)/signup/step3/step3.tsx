'use client';

import { useEffect, useState } from 'react';
import { useNav } from '@academix-admin/navigation-stack';
import { TextInput } from '@academix-admin/forms';
import { useLanguage } from '@/context/LanguageContext';
import AuthShell, { AuthHeading, AuthStepProgress, authFieldClasses, authStyles } from '@/components/AuthShell/AuthShell';
import { useErrorDialog } from '@/hooks/useErrorDialog';
import { SIGNUP_STEPS } from '../signup-rules';
import { useSignupStep3Model, type UsernameState } from './useSignupStep3Model';

const USERNAME_HELP: Record<UsernameState, string | undefined> = {
  initial: undefined,
  invalid: 'signup_username_format',
  checking: 'signup_username_checking',
  free: 'signup_username_free',
  taken: 'signup_username_taken',
  failed: 'signup_username_failed',
};

/**
 * Sign-up step 3 (ACADEMIX_PLAN 5.4 pair E5, the app's UserSignUpStepThreeScreen): phone number and
 * username. The view draws `useSignupStep3Model`.
 */
export default function SignUpStep3() {
  const { t } = useLanguage();
  const nav = useNav();
  const isTop = nav.isTop();
  const { showError, close: closeError } = useErrorDialog();
  const model = useSignupStep3Model();
  const [canGoBack, setCanGoBack] = useState(false);

  useEffect(() => {
    setCanGoBack(window.history.length > 1);
  }, []);

  useEffect(() => {
    if (model.needsStep1 && isTop) nav.go('step1');
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [model.needsStep1, isTop]);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    closeError();
    const result = await model.submit();
    if (!result) return;
    if (result.kind === 'free') nav.push('step4');
    else if (result.kind === 'failed') {
      if (result.error) console.error(result.error);
      showError(t('error_occurred'));
    }
  };

  const phoneStatus = model.phone === 'valid' ? 'valid' : model.phone === 'invalid' || model.phone === 'taken' ? 'error' : 'default';
  const phoneHelp =
    model.phone === 'invalid' ? t('signup_phone_invalid')
      : model.phone === 'short' ? t('signup_phone_short', { n: String(model.length) })
        : model.phone === 'taken' ? t('signup_phone_taken')
          : undefined;
  const usernameStatus =
    model.usernameState === 'free' ? 'valid'
      : model.usernameState === 'invalid' || model.usernameState === 'taken' || model.usernameState === 'failed' ? 'error'
        : 'default';
  const usernameHelp = USERNAME_HELP[model.usernameState];

  return (
    <AuthShell showBack={canGoBack} onBack={() => nav.pop()} busy={model.busy}>
      <AuthStepProgress step={3} total={SIGNUP_STEPS} />
      <AuthHeading title={t('signup_handle_title')} subtitle={t('signup_handle_subtitle')} />

      <form className={authStyles.form} onSubmit={handleSubmit}>
        <TextInput
          id="phoneNumber"
          name="phoneNumber"
          label={t('signup_phone_label')}
          hint={t('signup_phone_hint')}
          value={model.digits}
          onChange={(_, e) => model.setPhone(e.target.value)}
          prefix={model.code}
          keyboardType="numeric"
          inputProps={{ inputMode: 'numeric', autoComplete: 'tel-national' }}
          disabled={model.busy}
          required
          status={phoneStatus}
          helperText={phoneHelp}
          classNames={authFieldClasses(phoneStatus)}
        />

        <TextInput
          id="username"
          name="username"
          label={t('signup_username_label')}
          hint={t('signup_username_hint')}
          value={model.username}
          onChange={(_, e) => model.setUsername(e.target.value)}
          prefix="@"
          autoCapitalize="none"
          autoComplete="username"
          disabled={model.busy}
          required
          status={usernameStatus}
          helperText={usernameHelp ? t(usernameHelp) : undefined}
          classNames={authFieldClasses(usernameStatus)}
        />

        <button type="submit" className={authStyles.primary} disabled={!model.canContinue || model.busy}>
          {model.busy ? <span className={authStyles.spinner} aria-label={t('loading')} /> : t('continue')}
        </button>
      </form>
    </AuthShell>
  );
}
