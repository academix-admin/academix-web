'use client';

import { useState } from 'react';
import { useSignup } from '@/lib/stacks/signup-stack';
import { capitalizeWords } from '@/utils/textUtils';
import { emailState, nameState } from '../signup-rules';
import { browserSignupDeps, checkEmail, type EmailCheck, type SignupDeps } from '../signup-service';

/**
 * Step 1's view model (name and email; the app's UserSignUpViewModel.checkEmail). The answers live
 * in the `signup` state-stack so Back keeps them.
 */
export function useSignupStep1Model(deps: SignupDeps = browserSignupDeps) {
  const { signup, signup$ } = useSignup();
  const [taken, setTaken] = useState(false);
  const [busy, setBusy] = useState(false);

  const name = nameState(signup.fullName);
  const email = emailState(signup.email);
  const canContinue = name === 'valid' && email === 'valid' && !taken;

  const setName = (value: string) => signup$.setField({ field: 'fullName', value: capitalizeWords(value) });
  const setEmail = (value: string) => {
    setTaken(false);
    signup$.setField({ field: 'email', value });
  };

  /** Checks the email is free; on success the flow moves to step 2. */
  const submit = async (): Promise<EmailCheck | null> => {
    if (!canContinue) return null;
    setBusy(true);
    const result = await checkEmail(signup.email, deps);
    if (result.kind === 'taken') setTaken(true);
    if (result.kind === 'free') signup$.setStep(2);
    setBusy(false);
    return result;
  };

  return {
    fullName: signup.fullName,
    email: signup.email,
    nameState: name,
    emailState: taken ? ('taken' as const) : email,
    canContinue,
    busy,
    setName,
    setEmail,
    submit,
    /** A social sign-up arrives with its name and email already set: step 1 is skipped. */
    social: Boolean(signup.provider && signup.email),
    /** Records that a social sign-up moves straight to step 2. */
    skipStep1: () => signup$.setStep(2),
  };
}
