'use client';

import { useEffect, useState } from 'react';
import { StateStack } from '@academix-admin/state-stack';
import { useLanguage } from '@/context/LanguageContext';
import { useLogin } from '@/lib/stacks/login-stack';
import { useUserData } from '@/lib/stacks/user-stack';
import { useOtp } from '@/lib/stacks/otp-stack';
import { checkPassword, classifyLogin, displayLogin, loginStatus, type LoginKind } from './login-rules';
import { browserLoginDeps, signIn, type LoginDeps, type SignInResult } from './login-service';

/**
 * Login's view model (ACADEMIX_PLAN 5.5; the app's UserLoginViewModel). The page draws what this
 * returns and calls its intents; this never shows a message or navigates. The form lives in the
 * `login` state-stack, so coming back to the page keeps what was typed. The field text is the only
 * local state.
 */
export function useLoginModel(deps: LoginDeps = browserLoginDeps) {
  const { lang } = useLanguage();
  const { login, login$, __meta } = useLogin();
  const { userData$ } = useUserData();
  const { otpTimer$ } = useOtp();

  const [loginText, setLoginText] = useState('');
  const [loginKind, setLoginKind] = useState<LoginKind>('initial');
  const [passwordText, setPasswordText] = useState('');
  const [busy, setBusy] = useState(false);

  // Restore the field from the stack. A stored login is always a valid kind; only typing can
  // produce `error`, and that is never stored.
  useEffect(() => {
    if (login?.login) {
      const shown = displayLogin(login.login);
      const { kind } = classifyLogin(shown);
      setLoginKind(kind === 'error' ? 'initial' : kind);
      setLoginText(shown);
    } else {
      setLoginKind('initial');
    }
  }, [login.login]);

  useEffect(() => {
    setPasswordText(login?.password ?? '');
  }, [login.password]);

  const passwordValid = checkPassword(passwordText).valid;
  const canSubmit =
    loginKind !== 'error' && loginKind !== 'initial' && !!login.password && checkPassword(login.password).valid;

  const clearFields = () => {
    setLoginText('');
    setPasswordText('');
  };

  const setLogin = (raw: string) => {
    const typed = raw.trim();
    setLoginText(typed);
    const { kind, model } = classifyLogin(typed);
    setLoginKind(kind);
    if (kind === 'initial') login$.setField({ field: 'login', value: null });
    else if (model) login$.setField({ field: 'login', value: model });
  };

  const setPassword = (raw: string) => {
    setPasswordText(raw);
    login$.setField({ field: 'password', value: raw });
  };

  /** Signs in and says what happened; null when the form is not ready. */
  const submit = async (): Promise<SignInResult | null> => {
    if (!canSubmit || !login?.login) return null;
    setBusy(true);
    const result = await signIn(login.login, login.password || '', lang, deps);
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
    loginText,
    loginKind,
    loginStatus: loginStatus(loginKind),
    passwordText,
    passwordValid,
    canSubmit,
    busy,
    setLogin,
    setPassword,
    submit,
    clearFlow,
  };
}
