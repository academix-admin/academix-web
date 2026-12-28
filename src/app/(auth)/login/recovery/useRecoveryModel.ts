'use client';

import { useState } from 'react';
import { classifyLogin } from '../../shared/login-identifier';
import { useAccountDetails, type VerificationMethodModel } from '@/lib/stacks/login-stack';
import { useOtp } from '@/lib/stacks/otp-stack';
import { browserRecoveryDeps, checkRecoveryContact, sendRecoveryCode, type RecoveryDeps, type SendCodeResult } from './recovery-service';

/**
 * Recovery's view model (pair E4; the app's UserForgotPasswordViewModel.sendCode). The first method is
 * chosen to begin with, as in the app, so one tap sends the code.
 */
export function useRecoveryModel(deps: RecoveryDeps = browserRecoveryDeps) {
  const { accountDetails, __meta } = useAccountDetails();
  const { otpTimer$ } = useOtp();
  const methods: VerificationMethodModel[] = accountDetails?.methods ?? [];
  const [chosenType, setChosenType] = useState<string>();
  const [busy, setBusy] = useState(false);

  const [typed, setTyped] = useState('');

  const chosen = methods.find((m) => m.type === chosenType) ?? methods[0];
  // Found by username: the person writes the email or phone out in full, read as on the page before.
  const written = classifyLogin(chosen?.type === 'UserLoginType.phone' ? typed.replace(/[\s+()-]/g, '') : typed.trim()).model;
  const value = chosen?.value || (written?.loginType === chosen?.type ? written?.loginDetails ?? '' : '');

  /** Sends the code to the chosen method; on success the OTP timer starts. */
  const send = async (): Promise<{ result: SendCodeResult | { kind: 'wrong' } | { kind: 'wait' }; method: VerificationMethodModel } | null> => {
    if (!chosen || !value) return null;
    setBusy(true);
    const method = { type: chosen.type, value };
    if (!chosen.value) {
      const right = accountDetails?.accountDetails ? await checkRecoveryContact(accountDetails.accountDetails, value, deps) : 'failed';
      if (right !== 'yes') { setBusy(false); return { result: right === 'no' ? { kind: 'wrong' } : right === 'wait' ? { kind: 'wait' } : { kind: 'failed' }, method }; }
    }
    const result = await sendRecoveryCode(method, deps);
    if (result.kind === 'sent') otpTimer$.start(300);
    setBusy(false);
    return { result, method };
  };

  return {
    methods,
    chosen,
    choose: setChosenType,
    typed,
    setTyped,
    ready: Boolean(value),
    busy,
    send,
    hydrated: __meta.isHydrated,
    finish: () => __meta.clear(),
  };
}
