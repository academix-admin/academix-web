'use client';

import { useEffect, useState } from 'react';
import Link from 'next/link';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useNav } from '@academix-admin/navigation-stack';
import { TextInput } from '@academix-admin/forms';
import AuthShell, { AuthHeading, authFieldClasses, authStyles } from '@/components/AuthShell/AuthShell';
import { SocialAuthButtons } from '@/components/SocialAuthButtons';
import { signInGateStatus } from '@/utils/gate';
import { useErrorDialog } from '@/hooks/useErrorDialog';
import { useAwaitableRouter } from '@/hooks/useAwaitableRouter';
import { useLoginModel } from './useLoginModel';
import styles from './login.module.css';

/**
 * Login's view (ACADEMIX_PLAN 5.5). It draws `useLoginModel` and turns its results into messages
 * and the next page; the rules are in login-rules.ts and the sign-in in login-service.ts.
 */
export default function LoginUser() {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  const { replaceAndWait } = useAwaitableRouter();
  const { showError, close: closeError, errorDialogNode } = useErrorDialog();
  const model = useLoginModel();
  const [canGoBack, setCanGoBack] = useState(false);

  useEffect(() => {
    setCanGoBack(window.history.length > 1);
  }, []);

  // Back from a Google attempt the sign-in gate refused: no session comes back, and GoTrue hides
  // the reason, so a server gate_check (cf-ipcountry) recovers it.
  useEffect(() => {
    let flagged = false;
    try { flagged = sessionStorage.getItem('ax_auth_check') === '1'; if (flagged) sessionStorage.removeItem('ax_auth_check'); } catch { /* ignore */ }
    if (!flagged) return;
    (async () => {
      if (await signInGateStatus(lang)) showError(t('region_blocked'));
    })();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const handleSubmit = async (e?: React.FormEvent) => {
    e?.preventDefault();
    closeError();
    const result = await model.submit();
    if (!result) return;
    switch (result.kind) {
      case 'signedIn':
        nav.dispose();
        await replaceAndWait('/main');
        return;
      case 'needsOtp':
        nav.pushAndPopUntil('otp', (entry: any) => entry.key === 'login', {
          verificationType: result.verificationType,
          verificationValue: result.verificationValue,
          verificationRequest: 'SignUp',
        });
        return;
      case 'regionBlocked':
        showError(t('region_blocked'));
        return;
      case 'invalidCredentials':
        showError(t('invalid_login_credentials'));
        return;
      case 'failed':
        if (result.error) console.error(result.error);
        showError(t('error_occurred'));
    }
  };

  const cancelLogin = async () => {
    await nav.pop();
    nav.dispose();
    await model.clearFlow();
  };

  const handleForgotPassword = async () => {
    await model.clearFlow();
    closeError();
    nav.push('forgot_password');
  };

  const loginLoading = model.busy;
  const loginState = model.loginKind;
  const loginStatus = model.loginStatus;
  const isFormValid = model.canSubmit;

  // ACADEMIX_PLAN Part VIII 5.4, pair E3: the app's UserLoginScreen has the same layout.
  return (
    <AuthShell showBack={canGoBack} onBack={cancelLogin}>
      {loginLoading && <div className={styles.loginLoadingOverlay} aria-hidden="true" />}

      <AuthHeading title={t('great_seeing_again')} subtitle={t('login_subtitle')} />

      <form className={authStyles.form} onSubmit={handleSubmit}>
        <TextInput
          id="login"
          name="login"
          label={t('login_field_label')}
          hint={t('login_placeholder')}
          value={model.loginText}
          onChange={(_, e) => { closeError(); model.setLogin(e.target.value); }}
          required
          autoComplete="username"
          autoCapitalize="none"
          status={loginStatus}
          helperText={
            loginState === 'error' ? t('login_error')
              : loginState === 'username' ? t('login_username')
                : loginState === 'phone' ? t('login_phone')
                  : loginState === 'email' ? t('login_email')
                    : undefined
          }
          classNames={authFieldClasses(loginStatus)}
        />

        <TextInput
          id="password"
          name="password"
          label={t('password_field_label')}
          hint={t('password_placeholder')}
          value={model.passwordText}
          onChange={(_, e) => { closeError(); model.setPassword(e.target.value); }}
          secureToggle
          disabled={loginLoading}
          // current-password, so password managers offer the saved one (it said new-password).
          autoComplete="current-password"
          required
          inputProps={{ 'aria-invalid': !model.passwordValid }}
          classNames={authFieldClasses()}
        />
        <button type="button" className={`${authStyles.linkButton} ${authStyles.end}`} onClick={handleForgotPassword}>
          {t('forgot_password_short')}
        </button>

        {errorDialogNode}

        <button type="submit" className={authStyles.primary} disabled={!isFormValid || loginLoading}>
          {loginLoading ? <span className={authStyles.spinner} aria-label={t('loading')} /> : t('login')}
        </button>

        <div className={authStyles.divider}><span>{t('or_text')}</span></div>
        <SocialAuthButtons providers={['google']} theme={theme} disabled={loginLoading} onError={showError} />

        <p className={authStyles.footer}>
          {t('no_account_yet')}
          <Link className={authStyles.linkButton} href="/signup">{t('sign_up')}</Link>
        </p>
      </form>
    </AuthShell>
  );
}
