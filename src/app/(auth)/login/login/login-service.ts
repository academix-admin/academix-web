import type { LoginModel, SignInContact, UserData } from '@/models/user-data';
import { supabaseBrowser } from '@/lib/supabase/client';
import { fetchUserData, signInContact } from '@/utils/checkers';
import { signInGateStatus } from '@/utils/gate';

/**
 * Signing in, with no React: ask which email or phone this name and password open, sign in with it, and say what
 * happened. The page turns the result into the next page or a message. Everything it calls comes
 * in through `LoginDeps`, so `login-service.test.ts` runs it against fakes (ACADEMIX_PLAN 5.5).
 */

export type SignInResult =
  | { kind: 'signedIn'; user: UserData }
  | { kind: 'needsOtp'; verificationType: 'UserLoginType.email' | 'UserLoginType.phone'; verificationValue: string }
  | { kind: 'regionBlocked' }
  | { kind: 'invalidCredentials' }
  | { kind: 'wait' }
  | { kind: 'failed'; error?: unknown };

type Credentials = { email: string; password: string } | { phone: string; password: string };
type AuthError = { code?: string; status?: number } | null;

export interface LoginDeps {
  /** Null when the password is wrong or there is no such account: the server does not say which. */
  contact(login: LoginModel, password: string): Promise<SignInContact | 'wait' | null>;
  signInWithPassword(credentials: Credentials): Promise<{ data: { user: { id: string } | null }; error: AuthError }>;
  resend(request: { type: 'signup'; email: string } | { type: 'sms'; phone: string }): Promise<{ error: unknown }>;
  fetchUserData(userId: string, lang: string): Promise<UserData | null>;
  /** Truthy when the server's sign-in gate refuses this person (region, feature). */
  signInGateStatus(lang: string): Promise<unknown>;
}

export const browserLoginDeps: LoginDeps = {
  contact: signInContact,
  signInWithPassword: (credentials) => supabaseBrowser.auth.signInWithPassword(credentials),
  resend: (request) => supabaseBrowser.auth.resend(request),
  fetchUserData,
  signInGateStatus,
};

export async function signIn(
  login: LoginModel,
  password: string,
  lang: string,
  deps: LoginDeps = browserLoginDeps,
): Promise<SignInResult> {
  try {
    const account = await deps.contact(login, password);
    if (account === 'wait') return { kind: 'wait' };
    if (!account) return { kind: 'invalidCredentials' };

    const byEmail = account.type === 'UserLoginType.email';
    const byPhone = account.type === 'UserLoginType.phone';
    if (!byEmail && !byPhone) return { kind: 'failed' };

    // Sign-in runs through Supabase Auth, not the gated RPCs; the client pre-check was removed
    // (bypassable, and it caused false failures). Features.sign_in needs an Auth Hook server-side.
    const { data, error } = byEmail
      ? await deps.signInWithPassword({ email: account.contact, password })
      : await deps.signInWithPassword({ phone: account.contact, password });

    if (error) {
      // The sign-in gate raises inside GoTrue, which flattens it to a generic 500; a server
      // gate_check (real cf-ipcountry) recovers the reason.
      if (error.status === 500 || String(error.code) === 'unexpected_failure') {
        if (await deps.signInGateStatus(lang)) return { kind: 'regionBlocked' };
      }
      if (byEmail && error.code === 'email_not_confirmed') {
        const resent = await deps.resend({ type: 'signup', email: account.contact });
        if (resent.error) return { kind: 'failed', error: resent.error };
        return { kind: 'needsOtp', verificationType: 'UserLoginType.email', verificationValue: account.contact };
      }
      if (byPhone && error.code === 'phone_not_confirmed') {
        const resent = await deps.resend({ type: 'sms', phone: account.contact });
        if (resent.error) return { kind: 'failed', error: resent.error };
        return { kind: 'needsOtp', verificationType: 'UserLoginType.phone', verificationValue: account.contact };
      }
      if (error.code === 'invalid_credentials') return { kind: 'invalidCredentials' };
      return { kind: 'failed', error };
    }

    const user = data.user ? await deps.fetchUserData(data.user.id, lang) : null;
    return user ? { kind: 'signedIn', user } : { kind: 'failed' };
  } catch (error) {
    return { kind: 'failed', error };
  }
}
