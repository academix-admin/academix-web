'use client';

import { useRef, useState } from 'react';
import { StateStack } from '@academix-admin/state-stack';
import { useSignup } from '@/lib/stacks/signup-stack';
import { useSignupSecrets } from '@/lib/stacks/signup-secrets-stack';
import { useUserData } from '@/lib/stacks/user-stack';
import { NEW_PASSWORD_MIN_LENGTH, passwordRules } from '@/utils/password-rules';
import { pinState } from '@/utils/pin-rules';
import { profilePayload } from '../signup-rules';
import { browserAccountDeps, createOAuthAccount, type AccountDeps } from '../signup-service';

/** What submitting step 7 leads to: the code step (email sign-up), home (Google), or a message. */
export type Step7Result = { kind: 'verify' } | { kind: 'home' } | { kind: 'failed'; message?: string };

/**
 * Step 7's view model (the app's UserSignUpViewModel choosePassword/choosePin): a password and a
 * 6-digit PIN. Both live in `signup-secrets-stack`, in memory only, never in the persisted answers.
 * A Google sign-up has no password: its account is created here, with no code to enter.
 */
export function useSignupStep7Model(locale: string, deps: AccountDeps = browserAccountDeps) {
  const { signup, __meta } = useSignup();
  const { signupSecrets: secrets, signupSecrets$: secrets$ } = useSignupSecrets();
  const { userData$ } = useUserData();
  const [busy, setBusy] = useState(false);
  /*
   * Set once a Google account exists. The answers are cleared right after (so Back cannot reuse them),
   * which re-rendered this step with no provider and no name before /main had loaded: a flash of
   * "Create a password", then the needs-step-1 guard sent the person to step 1 (owner, 23 Dec). From
   * here the step holds still, busy, until the page is gone.
   */
  const doneRef = useRef(false);
  const [done, setDone] = useState(false);
  const finished = done || doneRef.current;

  const isOAuth = finished || signup.provider != null;
  const rules = passwordRules(secrets.password, NEW_PASSWORD_MIN_LENGTH);
  const pin = pinState(secrets.pin);
  const canSubmit = !finished && pin === 'ok' && (isOAuth || rules.valid);

  const submit = async (): Promise<Step7Result | null> => {
    if (!canSubmit || busy) return null;
    if (!isOAuth) return { kind: 'verify' };
    const payload = profilePayload(signup, secrets.pin);
    if (!payload || !signup.authUserId) return { kind: 'failed' };
    setBusy(true);
    const result = await createOAuthAccount(payload, signup.authUserId, locale, deps);
    if (result.kind === 'failed') {
      if (result.error) console.error('OAuth profile', result.error);
      setBusy(false);
      return { kind: 'failed', message: result.message };
    }
    doneRef.current = true;
    setDone(true);
    await StateStack.core.clearScope('secondary_flow');
    await userData$.set(result.user);
    __meta.clear();
    await StateStack.core.clearScope('signup_flow');
    return { kind: 'home' };
  };

  return {
    needsStep1: !finished && !signup.fullName && __meta.isHydrated,
    isOAuth,
    password: secrets.password,
    pinValue: secrets.pin,
    rules,
    pin,
    busy: busy || finished,
    canSubmit,
    setPassword: (value: string) => secrets$.setPassword(value),
    setPin: (value: string) => secrets$.setPin(value.replace(/\D/g, '')),
    submit,
  };
}
