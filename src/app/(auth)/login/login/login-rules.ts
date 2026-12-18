import type { LoginModel } from '@/models/user-data';

/**
 * Login's rules, with no React and no network, so they are tested on their own
 * (`login-rules.test.ts`). The app's UserLoginViewModel.getLoginModel and checkPassword are the same
 * rules (ACADEMIX_PLAN 5.5).
 */

/** What the login field holds: one of the three kinds of login, nothing yet, or not valid. */
export type LoginKind = 'initial' | 'email' | 'phone' | 'username' | 'error';

const isEmail = (value: string) => /^[\w-.]+@([\w-]+\.)+[\w-]{2,4}$/i.test(value);
const allNumber = (value: string) => /^\d+$/.test(value);
const hasUpperCase = (value: string) => /[A-Z]/.test(value);
const specialCharacters = (value: string) => value.match(/[^a-zA-Z0-9]/g) ?? [];

/**
 * Reads what was typed: an email as typed, a phone with `+`, a username with `@`. Nothing typed is
 * `initial`; anything else is `error`.
 */
export function classifyLogin(raw: string): { kind: LoginKind; model: LoginModel | null } {
  const value = raw.trim();
  if (value.length === 0) return { kind: 'initial', model: null };
  if (value.includes('@') && isEmail(value)) {
    return { kind: 'email', model: { loginType: 'UserLoginType.email', loginDetails: value } };
  }
  if (!value.includes('@') && allNumber(value)) {
    return { kind: 'phone', model: { loginType: 'UserLoginType.phone', loginDetails: `+${value}` } };
  }
  if (!isEmail(value) && !hasUpperCase(value) && specialCharacters(value).every((c) => c === '.' || c === '_')) {
    return { kind: 'username', model: { loginType: 'UserLoginType.username', loginDetails: `@${value}` } };
  }
  return { kind: 'error', model: null };
}

/** The value to show in the field for a stored login (without the `@` or `+` it was saved with). */
export function displayLogin(model: LoginModel | null): string {
  if (!model) return '';
  const { loginType, loginDetails } = model;
  if (loginType === 'UserLoginType.username' && loginDetails.startsWith('@')) return loginDetails.substring(1);
  if (loginType === 'UserLoginType.phone' && loginDetails.startsWith('+')) return loginDetails.substring(1);
  return loginDetails;
}

/**
 * The sign-in password check. DO NOT raise the length to 8 to match signup/reset: this checks an
 * EXISTING password, and accounts created before the minimum was raised still have 6- and
 * 7-character passwords. The stricter rule belongs only where a NEW password is chosen.
 */
export function checkPassword(value: string) {
  const hasUppercase = /[A-Z]/.test(value);
  const hasLowercase = /[a-z]/.test(value);
  const hasNumber = /[0-9]/.test(value);
  const hasSpecialChar = /[^A-Za-z0-9]/.test(value);
  const hasMinLength = value.length >= 6;
  return {
    hasUppercase,
    hasLowercase,
    hasNumber,
    hasSpecialChar,
    hasMinLength,
    valid: hasUppercase && hasLowercase && hasNumber && hasSpecialChar && hasMinLength,
  };
}

/** The field's look for a kind: red for not valid, green for a recognised login. */
export function loginStatus(kind: LoginKind): 'default' | 'valid' | 'error' {
  return kind === 'error' ? 'error' : kind === 'initial' ? 'default' : 'valid';
}
