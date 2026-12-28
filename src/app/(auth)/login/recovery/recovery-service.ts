import type { LoginModel, RecoveryContact } from '@/models/user-data';
import type { VerificationMethodModel } from '@/lib/stacks/login-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { recoveryContact } from '@/utils/checkers';

/**
 * Getting back into an account (pair E4), with no React: find the account and where a code can go,
 * send the code, set the new password. Each step returns a result the page turns into the next page
 * or a message. Dependencies come in through `RecoveryDeps`, so `recovery-service.test.ts` runs it on
 * fakes (ACADEMIX_PLAN 5.5). The app's UserForgotPasswordViewModel does the same three steps.
 */

export type FindRecoveryResult =
  | { kind: 'found'; methods: VerificationMethodModel[] }
  | { kind: 'notFound' }
  | { kind: 'wait' }
  | { kind: 'failed'; error?: unknown };

export type SendCodeResult = { kind: 'sent' } | { kind: 'failed'; error?: unknown };

export type NewPasswordResult = { kind: 'done' } | { kind: 'samePassword' } | { kind: 'failed'; error?: unknown };

type AuthError = { code?: string } | null;

export interface RecoveryDeps {
  contact(login: LoginModel, typed?: string): Promise<RecoveryContact | 'wait' | null>;
  /** Emails a recovery code. */
  sendEmailCode(email: string): Promise<{ error: AuthError }>;
  /** Texts a sign-in code to an existing account (never creates one). */
  sendPhoneCode(phone: string): Promise<{ error: AuthError }>;
  /** Sets the signed-in (just verified) user's password. */
  updatePassword(password: string): Promise<{ data: { user: { id: string } | null }; error: AuthError }>;
}

export const browserRecoveryDeps: RecoveryDeps = {
  contact: recoveryContact,
  sendEmailCode: (email) => supabaseBrowser.auth.resetPasswordForEmail(email),
  sendPhoneCode: (phone) => supabaseBrowser.auth.signInWithOtp({ phone, options: { shouldCreateUser: false } }),
  updatePassword: (password) => supabaseBrowser.auth.updateUser({ password }),
};

/** Finds the account and where its code can go (its email or its phone). For a username only a hint is known. */
export async function findRecovery(login: LoginModel, deps: RecoveryDeps = browserRecoveryDeps): Promise<FindRecoveryResult> {
  try {
    const account = await deps.contact(login);
    if (account === 'wait') return { kind: 'wait' };
    if (!account) return { kind: 'notFound' };
    if (account.type !== 'UserLoginType.email' && account.type !== 'UserLoginType.phone') return { kind: 'failed' };
    return { kind: 'found', methods: [account.fits ? { type: account.type, value: login.loginDetails } : { type: account.type, value: '', hint: account.hint }] };
  } catch (error) {
    return { kind: 'failed', error };
  }
}

/** A username's email or phone, typed in full: is it the account's own? */
export async function checkRecoveryContact(login: LoginModel, typed: string, deps: RecoveryDeps = browserRecoveryDeps): Promise<'yes' | 'no' | 'wait' | 'failed'> {
  try {
    const account = await deps.contact(login, typed);
    return account === 'wait' ? 'wait' : account?.fits ? 'yes' : 'no';
  } catch {
    return 'failed';
  }
}

export async function sendRecoveryCode(method: VerificationMethodModel, deps: RecoveryDeps = browserRecoveryDeps): Promise<SendCodeResult> {
  try {
    const send =
      method.type === 'UserLoginType.email' ? deps.sendEmailCode(method.value)
      : method.type === 'UserLoginType.phone' ? deps.sendPhoneCode(method.value)
      : null;
    if (!send) return { kind: 'failed' };
    const { error } = await send;
    return error ? { kind: 'failed', error } : { kind: 'sent' };
  } catch (error) {
    return { kind: 'failed', error };
  }
}

export async function setNewPassword(password: string, deps: RecoveryDeps = browserRecoveryDeps): Promise<NewPasswordResult> {
  try {
    const { data, error } = await deps.updatePassword(password);
    if (error) return error.code === 'same_password' ? { kind: 'samePassword' } : { kind: 'failed', error };
    return data?.user?.id ? { kind: 'done' } : { kind: 'failed' };
  } catch (error) {
    return { kind: 'failed', error };
  }
}
