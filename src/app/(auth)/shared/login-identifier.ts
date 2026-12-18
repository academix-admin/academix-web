import type { LoginModel } from '@/models/user-data';

/**
 * What a person types to say who they are (email, phone or username), read the same way on login and
 * forgot password. The app's UserLoginViewModel.getLoginModel is the same rule.
 */

export type LoginKind = 'initial' | 'email' | 'phone' | 'username' | 'error';

const isEmail = (value: string) => /^[\w-.]+@([\w-]+\.)+[\w-]{2,4}$/i.test(value);
const allNumber = (value: string) => /^\d+$/.test(value);
const hasUpperCase = (value: string) => /[A-Z]/.test(value);
const specialCharacters = (value: string) => value.match(/[^a-zA-Z0-9]/g) ?? [];

/**
 * An email as typed, a phone with `+`, a username with `@`. Nothing typed is `initial`; anything
 * else is `error`.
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

/** The field's look for a kind: red for not valid, green for a recognised login. */
export function loginStatus(kind: LoginKind): 'default' | 'valid' | 'error' {
  return kind === 'error' ? 'error' : kind === 'initial' ? 'default' : 'valid';
}

/** The helper line under the field for a kind (a translation key), or none. */
export function loginHelperKey(kind: LoginKind): string | undefined {
  return { error: 'login_error', username: 'login_username', phone: 'login_phone', email: 'login_email', initial: undefined }[kind];
}
