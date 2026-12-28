'use client';

import { useEffect, useState } from 'react';
import { useNav } from '@academix-admin/navigation-stack';
import { useLanguage } from '@/context/LanguageContext';
import AuthShell, { AuthHeading, authStyles } from '@/components/AuthShell/AuthShell';
import { useErrorDialog } from '@/hooks/useErrorDialog';
import { IdentifierField } from '../../shared/IdentifierField';
import { useForgotPasswordModel } from './useForgotPasswordModel';

/**
 * Forgot password (ACADEMIX_PLAN 5.4 pair E4, the app's UserForgotPasswordScreen): who are you, then
 * recovery. The view draws `useForgotPasswordModel` and turns its result into the next page or a
 * message.
 */
export default function ForgotPassword() {
  const { t } = useLanguage();
  const nav = useNav();
  const { showError, close: closeError, errorDialogNode } = useErrorDialog();
  const model = useForgotPasswordModel();
  const [canGoBack, setCanGoBack] = useState(false);

  useEffect(() => {
    setCanGoBack(window.history.length > 1);
  }, []);

  const back = () => {
    nav.pop();
    model.leave();
  };

  const handleSubmit = async (e?: React.FormEvent) => {
    e?.preventDefault();
    closeError();
    const result = await model.submit();
    if (!result) return;
    if (result.kind === 'found') {
      nav.replace('recovery');
    } else if (result.kind === 'notFound') {
      showError(t('recovery_not_found'));
    } else if (result.kind === 'wait') {
      showError(t('sign_in_wait'));
    } else {
      if (result.error) console.error(result.error);
      showError(t('error_occurred'));
    }
  };

  return (
    <AuthShell showBack={canGoBack} onBack={back} busy={model.busy}>
      <AuthHeading title={t('forgot_title')} subtitle={t('forgot_subtitle')} />

      <form className={authStyles.form} onSubmit={handleSubmit}>
        <IdentifierField
          id="accountDetails"
          value={model.identifier.text}
          kind={model.identifier.kind}
          onChange={(value) => { closeError(); model.identifier.set(value); }}
        />

        {errorDialogNode}

        <button type="submit" className={authStyles.primary} disabled={!model.canSubmit || model.busy}>
          {model.busy ? <span className={authStyles.spinner} aria-label={t('loading')} /> : t('continue')}
        </button>

        <p className={authStyles.footer}>
          {t('remembered_password')}
          <button type="button" className={authStyles.linkButton} onClick={back}>{t('login')}</button>
        </p>
      </form>
    </AuthShell>
  );
}
