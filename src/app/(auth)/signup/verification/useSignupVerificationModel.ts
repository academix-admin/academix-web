'use client';

import { useState } from 'react';
import { StateStack } from '@academix-admin/state-stack';
import { useSignup, type UserRegistrationData } from '@/lib/stacks/signup-stack';
import { useSignupSecrets } from '@/lib/stacks/signup-secrets-stack';
import { useOtp } from '@/lib/stacks/otp-stack';
import { profilePayload } from '../signup-rules';
import { browserAccountDeps, sendSignupCode, type AccountDeps, type CodeResult } from '../signup-service';

export type CodeChannel = 'email' | 'phone';

/** Where the code went, for the code screen. */
export type SentTo = { loginType: 'UserLoginType.email' | 'UserLoginType.phone'; value: string };

/**
 * Verification's view model (the app's UserSignUpViewModel chooseCodeMethod/signUpWithVerification):
 * email or text message for the code (email to begin with, so one tap sends it), then the account is
 * created and the code sent. The password and PIN come from the memory-only secrets stack; without
 * them (a reload) the page sends the person back to step 7.
 */
export function useSignupVerificationModel(deps: AccountDeps = browserAccountDeps) {
  const { signup, signup$, __meta } = useSignup();
  const { signupSecrets: secrets } = useSignupSecrets();
  const { otpTimer$ } = useOtp();
  const [busy, setBusy] = useState(false);

  const channel: CodeChannel = signup.verification === 'phone' ? 'phone' : 'email';

  const registration = (): UserRegistrationData | null => {
    const profile = profilePayload(signup, secrets.pin);
    if (!profile || !signup.email || !secrets.password) return null;
    return {
      ...profile,
      users_email: signup.email,
      users_login_type: channel === 'email' ? 'UserLoginType.email' : 'UserLoginType.phone',
      users_password: secrets.password,
    };
  };

  const send = async (): Promise<{ result: CodeResult; sentTo: SentTo } | null> => {
    const data = registration();
    if (!data || busy) return null;
    setBusy(true);
    const result = await sendSignupCode(data, deps);
    const sentTo: SentTo = {
      loginType: data.users_login_type,
      value: channel === 'email' ? data.users_email : data.users_phone,
    };
    if (result.kind === 'sent') otpTimer$.start(300);
    else setBusy(false);
    return { result, sentTo };
  };

  return {
    email: signup.email,
    phone: signup.phoneNumber,
    channel,
    choose: (value: string) => signup$.setField({ field: 'verification', value }),
    busy,
    send,
    /** After moving to the code screen: the answers, password and PIN are done with. */
    finish: () => StateStack.core.clearScope('signup_flow'),
    needsStep1: __meta.isHydrated && !signup.fullName,
    needsStep7: __meta.isHydrated && !!signup.fullName && (!secrets.password || !secrets.pin),
  };
}
