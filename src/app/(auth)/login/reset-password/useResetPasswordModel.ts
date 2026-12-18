'use client';

import { useState } from 'react';
import { confirmState, NEW_PASSWORD_MIN_LENGTH, passwordRules } from '@/utils/password-rules';
import { browserRecoveryDeps, setNewPassword, type NewPasswordResult, type RecoveryDeps } from '../recovery/recovery-service';

/**
 * Reset password's view model (pair E4; the app's UserForgotPasswordViewModel.changePassword). Both
 * fields stay in memory: a password is never written to a state-stack.
 */
export function useResetPasswordModel(deps: RecoveryDeps = browserRecoveryDeps) {
  const [password, setPassword] = useState('');
  const [confirm, setConfirm] = useState('');
  const [busy, setBusy] = useState(false);

  const rules = passwordRules(password, NEW_PASSWORD_MIN_LENGTH);
  const match = confirmState(password, confirm);
  const canSubmit = rules.valid && match === 'match';

  const submit = async (): Promise<NewPasswordResult | null> => {
    if (!canSubmit) return null;
    setBusy(true);
    const result = await setNewPassword(password, deps);
    if (result.kind !== 'done') setBusy(false); // on success the page moves to login
    return result;
  };

  return { password, setPassword, confirm, setConfirm, rules, match, canSubmit, busy, submit };
}
