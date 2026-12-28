import { supabaseBrowser } from '@/lib/supabase/client';
import { signInGateStatus } from '@/utils/gate';

/**
 * The code screen's server calls, with no React (pairs E4 and E5, ACADEMIX_PLAN 5.5). Sign-up and
 * recovery share the screen; dependencies come in through `OtpDeps`, so `otp-service.test.ts` runs
 * them on fakes.
 */

export type OtpRequest = 'SignUp' | 'Recovery';
export type OtpChannel = 'UserLoginType.email' | 'UserLoginType.phone';

type AuthAnswer = { data?: { user?: { id: string } | null } | null; error?: unknown };

export interface OtpDeps {
  /** Supabase `auth.verifyOtp`. */
  verifyOtp(params: { email?: string; phone?: string; token: string; type: 'email' | 'recovery' | 'sms' }): Promise<AuthAnswer>;
  /** Supabase `auth.resend` (sign-up codes). */
  resend(params: { email?: string; phone?: string; type: 'signup' | 'sms' }): Promise<{ error?: unknown }>;
  /** A new recovery code by email (`auth.resetPasswordForEmail`). */
  recoveryByEmail(email: string): Promise<{ error?: unknown }>;
  /** A new recovery code by text (`auth.signInWithOtp`, never creating a user). */
  recoveryByPhone(phone: string): Promise<{ error?: unknown }>;
  /** Non-null when the region or cohort gate refuses the person (`signInGateStatus`). */
  gateStatus(locale: string): Promise<string | null | undefined>;
}

export const browserOtpDeps: OtpDeps = {
  verifyOtp: (params) => supabaseBrowser.auth.verifyOtp(params as never) as Promise<AuthAnswer>,
  resend: (params) => supabaseBrowser.auth.resend(params as never),
  recoveryByEmail: (email) => supabaseBrowser.auth.resetPasswordForEmail(email),
  recoveryByPhone: (phone) => supabaseBrowser.auth.signInWithOtp({ phone, options: { shouldCreateUser: false } }),
  gateStatus: signInGateStatus,
};

export type VerifyResult =
  | { kind: 'verified'; userId: string | null }
  | { kind: 'wrong' }
  | { kind: 'regionBlocked' }
  | { kind: 'failed'; error?: unknown };

/** The verifyOtp `type` for each request and channel. */
export function verifyType(request: OtpRequest, channel: OtpChannel): 'email' | 'recovery' | 'sms' {
  if (channel === 'UserLoginType.phone') return 'sms';
  return request === 'SignUp' ? 'email' : 'recovery';
}

/**
 * Checks the code. Completing a code makes a session, so a person the region gate refuses is turned
 * away by the auth.sessions trigger, which supabase-js reports as a plain 500; that is told apart from
 * a wrong code by asking the gate.
 */
export async function verifyCode(
  request: OtpRequest,
  channel: OtpChannel,
  value: string,
  token: string,
  locale: string,
  deps: OtpDeps = browserOtpDeps,
): Promise<VerifyResult> {
  try {
    const type = verifyType(request, channel);
    const answer = await deps.verifyOtp(channel === 'UserLoginType.email' ? { email: value, token, type } : { phone: value, token, type });
    if (answer.error) {
      const e = answer.error as { status?: number; code?: string };
      if (e?.status === 500 || String(e?.code) === 'unexpected_failure') {
        if (await deps.gateStatus(locale)) return { kind: 'regionBlocked' };
      }
      return { kind: 'wrong' };
    }
    return { kind: 'verified', userId: answer.data?.user?.id ?? null };
  } catch (error) {
    return { kind: 'failed', error };
  }
}

/** Sends a new code the same way as the first. */
export async function resendCode(
  request: OtpRequest,
  channel: OtpChannel,
  value: string,
  deps: OtpDeps = browserOtpDeps,
): Promise<{ kind: 'sent' } | { kind: 'failed'; error?: unknown }> {
  try {
    const email = channel === 'UserLoginType.email';
    const { error } = request === 'SignUp'
      ? await deps.resend(email ? { email: value, type: 'signup' } : { phone: value, type: 'sms' })
      : email ? await deps.recoveryByEmail(value) : await deps.recoveryByPhone(value);
    return error ? { kind: 'failed', error } : { kind: 'sent' };
  } catch (error) {
    return { kind: 'failed', error };
  }
}

/** Why a code was not sent: one was asked for too soon, this phone cannot be texted (or texting is off), or it did not go through. */
export type SendRefusal = 'soon' | 'phone' | 'failed';
export function sendRefusal(error: unknown): SendRefusal {
  const e = (error ?? {}) as { status?: number; code?: string };
  const code = String(e.code ?? '');
  if (e.status === 429 || /rate_limit/.test(code)) return 'soon';
  return /^(phone_provider_disabled|sms_send_failed|otp_disabled|phone_not_confirmed|validation_failed)$/.test(code) ? 'phone' : 'failed';
}

/** "4:05" for the resend countdown. */
export function countdown(seconds: number): string {
  const s = Math.max(0, Math.floor(seconds));
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
}
