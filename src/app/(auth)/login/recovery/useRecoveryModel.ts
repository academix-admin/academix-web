'use client';

import { useState } from 'react';
import { useAccountDetails, type VerificationMethodModel } from '@/lib/stacks/login-stack';
import { useOtp } from '@/lib/stacks/otp-stack';
import { browserRecoveryDeps, sendRecoveryCode, type RecoveryDeps, type SendCodeResult } from './recovery-service';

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

  const chosen = methods.find((m) => m.type === chosenType) ?? methods[0];

  /** Sends the code to the chosen method; on success the OTP timer starts. */
  const send = async (): Promise<{ result: SendCodeResult; method: VerificationMethodModel } | null> => {
    if (!chosen) return null;
    setBusy(true);
    const result = await sendRecoveryCode(chosen, deps);
    if (result.kind === 'sent') otpTimer$.start(300);
    setBusy(false);
    return { result, method: chosen };
  };

  return {
    methods,
    chosen,
    choose: setChosenType,
    busy,
    send,
    hydrated: __meta.isHydrated,
    finish: () => __meta.clear(),
  };
}
