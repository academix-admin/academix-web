'use client';

import { useState } from 'react';
import { StateStack } from '@academix-admin/state-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useLogin } from '@/lib/stacks/login-stack';
import { useUserData } from '@/lib/stacks/user-stack';
import { useOtp } from '@/lib/stacks/otp-stack';
import { useIdentifier } from '../../shared/IdentifierField';
import { checkPassword } from './login-rules';
import { browserLoginDeps, signIn, type LoginDeps, type SignInResult } from './login-service';

/**
 * Login's view model (ACADEMIX_PLAN 5.5; the app's UserLoginViewModel). The page draws what this
 * returns and calls its intents; this never shows a message or navigates. What was typed in the
 * login field lives in the `login` state-stack, so coming back to the page keeps it. The password
 * stays in memory only: that stack persists to the browser's storage.
 */
export function useLoginModel(deps: LoginDeps = browserLoginDeps) {
  const { lang } = useLanguage();
  const { login, login$, __meta } = useLogin();
  const { userData$ } = useUserData();
  const { otpTimer$ } = useOtp();

  const identifier = useIdentifier(login.login, (model) => login$.setField({ field: 'login', value: model }));
  const [passwordText, setPasswordText] = useState('');
  const [busy, setBusy] = useState(false);

  const passwordValid = checkPassword(passwordText).valid;
  const canSubmit = identifier.ready && passwordValid;

  const clearFields = () => {
    identifier.clear();
    setPasswordText('');
  };

  /** Signs in and says what happened; null when the form is not ready. */
  const submit = async (): Promise<SignInResult | null> => {
    if (!canSubmit || !login?.login) return null;
    setBusy(true);
    const result = await signIn(login.login, passwordText, lang, deps);
    if (result.kind === 'signedIn') {
      await StateStack.core.clearScope('secondary_flow');
      await StateStack.core.clearScope('login_flow');
      await userData$.set(result.user);
      __meta.clear();
      clearFields();
      return result; // stays busy while the page moves to /main
    }
    if (result.kind === 'needsOtp') {
      otpTimer$.start(300);
      await StateStack.core.clearScope('login_flow');
      clearFields();
    }
    setBusy(false);
    return result;
  };

  /** Leaving login (back, or Forgot password): the half-typed form is not kept. */
  const clearFlow = async () => {
    await StateStack.core.clearScope('login_flow');
    clearFields();
  };

  return {
    identifier,
    passwordText,
    passwordValid,
    canSubmit,
    busy,
    setPassword: setPasswordText,
    submit,
    clearFlow,
  };
}
