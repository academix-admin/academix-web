'use client';

import { useState } from 'react';
import { TextInput } from '@academix-admin/forms';
import { useNav } from '@academix-admin/navigation-stack';
import { useLanguage } from '@/context/LanguageContext';
import { AuthHeading, AuthPasswordChecklist, authFieldClasses, authStyles } from '@/components/AuthShell/AuthShell';
import { NEW_PASSWORD_MIN_LENGTH } from '@/utils/password-rules';
import { useResetPasswordModel } from '../../../../(auth)/login/reset-password/useResetPasswordModel';
import SecurityFrame from '../security-shared/SecurityFrame';
import { REVERIFY_CODES } from '../security-shared/security-service';
import styles from '../security-shared/security.module.css';

/**
 * A new password (ACADEMIX_PLAN 5.4b, 21 Dec), after the code: the same fields and rules as sign-in's
 * reset (useResetPasswordModel), then back to Security. The app's SecurityPasswordScreen is the same.
 *
 * GoTrue can answer "verify again" (reauthentication_needed, current_password_required,
 * current_password_invalid) when the session is not a fresh recovery one; that is normally
 * unreachable after the code, and if it happens the person is sent to verify again rather than shown
 * a dead error or asked for a password they may not have (Google-only accounts).
 */
export default function PasswordManagement() {
  const { t } = useLanguage();
  const nav = useNav();
  nav.title(t('page_title_password_management'));
  const model = useResetPasswordModel();
  const [error, setError] = useState('');
  const confirmStatus = model.match === 'match' ? 'valid' : model.match === 'mismatch' ? 'error' : 'default';

  const submit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError('');
    const result = await model.submit();
    if (!result) return;
    if (result.kind === 'done') { nav.pop(); return; }
    if (result.kind === 'samePassword') { setError(t('same_password')); return; }
    const code = (result.error as { code?: string } | undefined)?.code;
    if (code && REVERIFY_CODES.includes(code)) {
      nav.push('security_verification', { request: 'Password' });
      return;
    }
    if (result.error) console.error(result.error);
    setError(t('error_occurred'));
  };

  return (
    <SecurityFrame title={t('security_page_title')} onBack={() => nav.pop()} busy={model.busy}>
      <AuthHeading title={t('sec_password_title')} subtitle={t('sec_password_subtitle')} />
      <form className={authStyles.form} onSubmit={submit}>
        {/* For password managers: which account this new password belongs to. */}
        <input type="text" name="username" autoComplete="username" hidden readOnly aria-hidden="true" />
        <TextInput
          id="new-password"
          name="password"
          label={t('new_password_label')}
          hint={t('new_password_hint')}
          value={model.password}
          onChange={(_, e) => { setError(''); model.setPassword(e.target.value); }}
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
          onChange={(_, e) => { setError(''); model.setConfirm(e.target.value); }}
          secureToggle
          disabled={model.busy}
          autoComplete="new-password"
          required
          status={confirmStatus}
          helperText={model.match === 'match' ? t('passwords_match') : model.match === 'mismatch' ? t('passwords_differ') : undefined}
          inputProps={{ 'aria-invalid': model.match === 'mismatch' }}
          classNames={authFieldClasses(confirmStatus)}
        />
        {error && <p className={styles.error} role="alert">{error}</p>}
        <button type="submit" className={authStyles.primary} disabled={!model.canSubmit || model.busy}>
          {model.busy ? <span className={authStyles.spinner} aria-label={t('loading')} /> : t('sec_password_save')}
        </button>
      </form>
    </SecurityFrame>
  );
}
