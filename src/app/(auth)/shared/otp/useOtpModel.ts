'use client';

import { useEffect, useRef, useState } from 'react';
import { StateStack } from '@academix-admin/state-stack';
import { useOtp } from '@/lib/stacks/otp-stack';
import { useUserData } from '@/lib/stacks/user-stack';
import { fetchUserData } from '@/utils/checkers';
import { PIN_LENGTH } from '@/utils/pin-rules';
import { browserOtpDeps, resendCode, sendRefusal, verifyCode, type OtpChannel, type OtpDeps, type OtpRequest } from './otp-service';

export type CodeState = 'idle' | 'checking' | 'wrong' | 'regionBlocked' | 'failed' | 'resent' | 'resendFailed' | 'tooSoon';

/** Where a right code leads: home (sign-up), the new password (recovery), or the start again. */
export type CodeOutcome = { kind: 'home' } | { kind: 'reset' } | { kind: 'restart' };

const RESEND_AFTER_S = 300;

/**
 * The code screen's view model (pairs E4 and E5; the app's UserOtpCheckViewModel). The code is checked
 * as soon as six digits are in. Resending waits for the countdown the code was sent with (a display
 * countdown, not a poll). After a sign-up the user is loaded here, since the create call returns no
 * record (D14).
 */
export function useOtpModel(request: OtpRequest, channel: OtpChannel, value: string, locale: string, deps: OtpDeps = browserOtpDeps, { clearWrong = false } = {}) {
  const { otpTimer, otpTimer$, __meta } = useOtp();
  const { userData$ } = useUserData();
  const [code, setCodeValue] = useState('');
  const [state, setState] = useState<CodeState>('idle');
  const [turn, setTurn] = useState(0);
  const [resending, setResending] = useState(false);
  const [remaining, setRemaining] = useState(0);
  const checkingNow = useRef(false);

  useEffect(() => {
    if (!otpTimer.isRunning || !otpTimer.expiresAt) {
      setRemaining(0);
      return;
    }
    const tick = () => {
      const left = Math.max(0, Math.floor((otpTimer.expiresAt - Date.now()) / 1000));
      setRemaining(left);
      if (left === 0) otpTimer$.stop();
    };
    tick();
    const id = setInterval(tick, 1000);
    return () => clearInterval(id);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [otpTimer.expiresAt, otpTimer.isRunning]);

  const finish = async (userId: string | null): Promise<CodeOutcome> => {
    if (request === 'Recovery') {
      __meta.clear();
      return { kind: 'reset' };
    }
    const user = userId ? await fetchUserData(userId, locale) : null;
    if (!user) {
      __meta.clear();
      return { kind: 'restart' };
    }
    await StateStack.core.clearScope('secondary_flow');
    await userData$.set(user);
    __meta.clear();
    return { kind: 'home' };
  };

  /** A change in the boxes; the sixth digit checks the code. Returns where a right code leads. */
  const enter = async (next: string): Promise<CodeOutcome | null> => {
    setCodeValue(next);
    if (state !== 'checking' && state !== 'idle') setState('idle');
    if (next.length !== PIN_LENGTH || checkingNow.current) return null;
    checkingNow.current = true;
    setState('checking');
    const result = await verifyCode(request, channel, value, next, locale, deps);
    checkingNow.current = false;
    if (result.kind !== 'verified') {
      if (result.kind === 'failed' && result.error) console.error('verify code', result.error);
      setState(result.kind);
      if (clearWrong && result.kind === 'wrong') { setCodeValue(''); setTurn((n) => n + 1); }
      if (typeof navigator !== 'undefined' && navigator.vibrate) navigator.vibrate(200);
      return null;
    }
    return finish(result.userId);
  };

  const resend = async () => {
    if (resending || remaining > 0) return;
    setResending(true);
    const result = await resendCode(request, channel, value, deps);
    if (result.kind === 'sent') {
      otpTimer$.start(RESEND_AFTER_S);
      setCodeValue('');
      setState('resent');
    } else {
      if (result.error) console.error('resend code', result.error);
      setState(sendRefusal(result.error) === 'soon' ? 'tooSoon' : 'resendFailed');
    }
    setResending(false);
  };

  return {
    code,
    state,
    /** Goes up when a wrong code was cleared (`clearWrong`): give it to the boxes as their key, so typing starts at the first. */
    turn,
    remaining,
    resending,
    checking: state === 'checking',
    enter,
    resend,
    /** Opened with no code on its way (a reload after the timer's 10 minutes): back to the start. */
    expired: __meta.isHydrated && !otpTimer.expiresAt,
  };
}
