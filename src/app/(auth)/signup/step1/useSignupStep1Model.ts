'use client';

import { useSignup } from '@/lib/stacks/signup-stack';
import { capitalizeWords } from '@/utils/textUtils';
import { emailState, nameState } from '../signup-rules';

/**
 * Step 1's view model (name and email; the app's UserSignUpViewModel.continueFromStepOne). The
 * answers live in the `signup` state-stack so Back keeps them.
 *
 * The email is not checked against existing accounts (D14): anyone could use that to learn who has
 * an account. An address that already has one is answered at verification exactly like a new one,
 * and its owner is told by email instead.
 */
export function useSignupStep1Model() {
  const { signup, signup$ } = useSignup();

  const name = nameState(signup.fullName);
  const email = emailState(signup.email);
  const canContinue = name === 'valid' && email === 'valid';

  const setName = (value: string) => signup$.setField({ field: 'fullName', value: capitalizeWords(value) });
  const setEmail = (value: string) => signup$.setField({ field: 'email', value: value.trim() });

  /** A valid name and email move the flow to step 2. */
  const submit = (): boolean => {
    if (!canContinue) return false;
    signup$.setStep(2);
    return true;
  };

  return {
    fullName: signup.fullName,
    email: signup.email,
    nameState: name,
    emailState: email,
    canContinue,
    setName,
    setEmail,
    submit,
    /** A social sign-up arrives with its name and email already set: step 1 is skipped. */
    social: Boolean(signup.provider && signup.email),
    /** Records that a social sign-up moves straight to step 2. */
    skipStep1: () => signup$.setStep(2),
  };
}
