'use client';

import { useEffect, useRef, useState } from 'react';
import { useSignup } from '@/lib/stacks/signup-stack';
import { capitalize, getLastNameOrSingle } from '@/utils/textUtils';
import { phoneState, usernameFormat } from '../signup-rules';
import { browserSignupDeps, checkPhone, checkUsername, type Availability, type SignupDeps } from '../signup-service';

export type UsernameState = 'initial' | 'invalid' | 'checking' | 'free' | 'taken' | 'failed';

const CHECK_AFTER_MS = 500;

/**
 * Step 3's view model (phone and username; the app's UserSignUpViewModel checkUsername / checkPhone).
 * The username is checked as you type, half a second after the last key, and only the latest answer
 * counts. The phone is checked on Continue.
 */
export function useSignupStep3Model(deps: SignupDeps = browserSignupDeps) {
  const { signup, signup$, __meta } = useSignup();
  const code = signup.country?.country_phone_code ?? '';
  const length = signup.country?.country_phone_digit ?? 0;

  const [digits, setDigits] = useState(() => (signup.phoneNumber ? signup.phoneNumber.replace(code, '') : ''));
  const [phoneTaken, setPhoneTaken] = useState(false);
  const [username, setUsernameText] = useState(() => signup.username.replace('@', ''));
  const [usernameState, setUsernameState] = useState<UsernameState>(() => (signup.username ? 'free' : 'initial'));
  const [busy, setBusy] = useState(false);
  const latest = useRef(0);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => () => {
    if (timer.current) clearTimeout(timer.current);
  }, []);

  const phone = phoneTaken ? ('taken' as const) : phoneState(digits, length);

  const setPhone = (value: string) => {
    const next = value.slice(0, Math.max(length, 1) + 4); // room to show "digits only" without growing forever
    setDigits(next);
    setPhoneTaken(false);
    signup$.setField({ field: 'phoneNumber', value: phoneState(next, length) === 'valid' ? `${code}${next}` : '' });
  };

  const setUsername = (raw: string) => {
    const value = raw.replace('@', '').trim();
    setUsernameText(value);
    signup$.setField({ field: 'username', value: '' });
    if (timer.current) clearTimeout(timer.current);
    const format = usernameFormat(value);
    if (format !== 'ok') {
      latest.current += 1;
      setUsernameState(format);
      return;
    }
    const ask = ++latest.current;
    setUsernameState('checking');
    timer.current = setTimeout(async () => {
      const result = await checkUsername(value, deps);
      if (ask !== latest.current) return; // a newer name was typed
      setUsernameState(result.kind);
      if (result.kind === 'free') signup$.setField({ field: 'username', value: `@${value}` });
      else if (result.kind === 'failed' && result.error) console.error('username', result.error);
    }, CHECK_AFTER_MS);
  };

  const canContinue = phone === 'valid' && usernameState === 'free';

  /** Checks the phone is free; on success the flow moves to step 4. */
  const submit = async (): Promise<Availability | null> => {
    if (!canContinue) return null;
    setBusy(true);
    const result = await checkPhone(`${code}${digits}`, deps);
    if (result.kind === 'taken') setPhoneTaken(true);
    if (result.kind === 'free') signup$.setStep(4);
    setBusy(false);
    return result;
  };

  return {
    firstName: capitalize(getLastNameOrSingle(signup.fullName || '')),
    needsStep1: !signup.fullName && __meta.isHydrated,
    code,
    length,
    digits,
    phone,
    username,
    usernameState,
    setPhone,
    setUsername,
    canContinue,
    busy,
    submit,
  };
}
