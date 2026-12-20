'use client';

import { useEffect, useState } from 'react';
import { useRouter } from 'next/navigation';
import { useNav } from '@academix-admin/navigation-stack';
import { TextInput } from '@academix-admin/forms';
import { useLanguage } from '@/context/LanguageContext';
import { useErrorDialog } from '@/hooks/useErrorDialog';
import { useSignup } from '@/lib/stacks/signup-stack';
import AuthShell, {
  AuthHeading,
  AuthPasswordChecklist,
  AuthPinField,
  AuthStepProgress,
  authFieldClasses,
  authStyles,
} from '@/components/AuthShell/AuthShell';
import { NEW_PASSWORD_MIN_LENGTH } from '@/utils/password-rules';
import type { PinState } from '@/utils/pin-rules';
import { SIGNUP_STEPS } from '../signup-rules';
import SocialSignOut from '../shared/SocialSignOut';
import { useSignupStep7Model } from './useSignupStep7Model';

const PIN_HELP: Record<PinState, string> = {
  empty: 'signup_pin_help',
  incomplete: 'signup_pin_help',
  invalid: 'signup_pin_digits',
  weak: 'signup_pin_weak',
  ok: 'signup_pin_ok',
};

/**
 * Sign-up step 7 (ACADEMIX_PLAN 5.4 pair E5, the app's UserSignUpStepSevenScreen): a password with
 * its rules filling in, and a 6-digit PIN that refuses guessable ones. A Google sign-up has no
 * password; its account is created here and the person lands on /main.
 */
export default function SignUpStep7() {
  const { t, lang } = useLanguage();
  const nav = useNav();
  const router = useRouter();
  const isTop = nav.isTop();
  const { signup } = useSignup();
  const { showError, close: closeError, errorDialogNode } = useErrorDialog();
  const model = useSignupStep7Model(lang);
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
    if (result.kind === 'verify') nav.push('verification');
    else if (result.kind === 'home') {
      nav.dispose();
      router.replace('/main');
    } else showError(result.message || t('unable_to_create_account'));
  };

  const pinStatus = model.pin === 'ok' ? 'valid' : model.pin === 'weak' || model.pin === 'invalid' ? 'error' : 'default';

  return (
    <AuthShell showBack={canGoBack} onBack={() => nav.pop()} busy={model.busy}>
      <AuthStepProgress step={7} total={SIGNUP_STEPS} />
      <AuthHeading
        title={t(model.isOAuth ? 'signup_pin_title' : 'signup_secure_title')}
        subtitle={t(model.isOAuth ? 'signup_pin_subtitle' : 'signup_secure_subtitle')}
      />

      <form className={authStyles.form} onSubmit={handleSubmit}>
        {!model.isOAuth && (
          <>
            {/* For password managers: which account this new password belongs to. */}
            <input type="text" name="username" autoComplete="username" value={signup.email} hidden readOnly aria-hidden="true" />
            <TextInput
              id="password"
              name="password"
              label={t('signup_password_label')}
              hint={t('new_password_hint')}
              value={model.password}
              onChange={(_, e) => { closeError(); model.setPassword(e.target.value); }}
              secureToggle
              disabled={model.busy}
              autoComplete="new-password"
              autoFocus
              required
              inputProps={{ 'aria-invalid': model.password.length > 0 && !model.rules.valid, 'aria-describedby': 'password-rules' }}
              classNames={authFieldClasses()}
            />
            <div id="password-rules">
              <AuthPasswordChecklist password={model.password} minLength={NEW_PASSWORD_MIN_LENGTH} />
            </div>
          </>
        )}

        <AuthPinField
          id="pin"
          label={t('signup_pin_label')}
          value={model.pinValue}
          onChange={(value) => { closeError(); model.setPin(value); }}
          status={pinStatus}
          helperText={t(PIN_HELP[model.pin])}
          disabled={model.busy}
          autoFocus={model.isOAuth}
        />

        {errorDialogNode}

        <button type="submit" className={authStyles.primary} disabled={!model.canSubmit || model.busy}>
          {model.busy
            ? <span className={authStyles.spinner} aria-label={t('loading')} />
            : t(model.isOAuth ? 'signup_create_account' : 'continue')}
        </button>
      </form>
      <SocialSignOut disabled={model.busy} />
    </AuthShell>
  );
}
