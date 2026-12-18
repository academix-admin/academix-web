'use client';

import { useEffect, useState } from 'react';
import { useNav } from '@academix-admin/navigation-stack';
import { TextInput } from '@academix-admin/forms';
import { useLanguage } from '@/context/LanguageContext';
import AuthShell, { AuthHeading, AuthPasswordChecklist, authFieldClasses, authStyles } from '@/components/AuthShell/AuthShell';
import { useErrorDialog } from '@/hooks/useErrorDialog';
import { capitalize, getLastNameOrSingle } from '@/utils/textUtils';
import { NEW_PASSWORD_MIN_LENGTH } from '@/utils/password-rules';
import { useResetPasswordModel } from './useResetPasswordModel';

/**
 * Reset password (ACADEMIX_PLAN 5.4 pair E4, the app's UserPasswordResetScreen): the new password
 * with its rules filling in, the same again, then login. The view draws `useResetPasswordModel`.
 */
export default function ResetPassword({ names }: { names?: string }) {
  const { t } = useLanguage();
  const nav = useNav();
  const { showError, close: closeError, errorDialogNode } = useErrorDialog();
  const model = useResetPasswordModel();
  const [canGoBack, setCanGoBack] = useState(false);

  useEffect(() => {
    setCanGoBack(window.history.length > 1);
  }, []);

  const name = names ? capitalize(getLastNameOrSingle(names)) : '';
  const confirmStatus = model.match === 'match' ? 'valid' : model.match === 'mismatch' ? 'error' : 'default';

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    closeError();
    const result = await model.submit();
    if (!result) return;
    if (result.kind === 'done') nav.go('login');
    else if (result.kind === 'samePassword') showError(t('same_password'));
    else {
      if (result.error) console.error(result.error);
      showError(t('error_occurred'));
    }
  };

  return (
    <AuthShell showBack={canGoBack} onBack={() => nav.pop()} busy={model.busy}>
      <AuthHeading
        title={t('reset_title')}
        subtitle={name ? t('reset_subtitle', { name }) : t('reset_subtitle_plain')}
      />

      <form className={authStyles.form} onSubmit={handleSubmit}>
        {/* For password managers: which account this new password belongs to. */}
        <input type="text" name="username" autoComplete="username" hidden readOnly aria-hidden="true" />

        <TextInput
          id="new-password"
          name="password"
          label={t('new_password_label')}
          hint={t('new_password_hint')}
          value={model.password}
          onChange={(_, e) => { closeError(); model.setPassword(e.target.value); }}
          secureToggle
          disabled={model.busy}
          autoComplete="new-password"
          required
          inputProps={{ 'aria-invalid': model.password.length > 0 && !model.rules.valid, 'aria-describedby': 'password-rules' }}
          classNames={authFieldClasses()}
        />
        <div id="password-rules">
          <AuthPasswordChecklist password={model.password} minLength={NEW_PASSWORD_MIN_LENGTH} />
        </div>

        <TextInput
          id="confirm-password"
          name="confirm-password"
          label={t('confirm_new_password_label')}
          hint={t('confirm_new_password_hint')}
          value={model.confirm}
          onChange={(_, e) => { closeError(); model.setConfirm(e.target.value); }}
          secureToggle
          disabled={model.busy}
          autoComplete="new-password"
          required
          status={confirmStatus}
          helperText={
            model.match === 'match' ? t('passwords_match') : model.match === 'mismatch' ? t('passwords_differ') : undefined
          }
          inputProps={{ 'aria-invalid': model.match === 'mismatch' }}
          classNames={authFieldClasses(confirmStatus)}
        />

        {errorDialogNode}

        <button type="submit" className={authStyles.primary} disabled={!model.canSubmit || model.busy}>
          {model.busy ? <span className={authStyles.spinner} aria-label={t('loading')} /> : t('reset_button')}
        </button>
      </form>
    </AuthShell>
  );
}
