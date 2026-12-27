import { NEW_PASSWORD_MIN_LENGTH, passwordRules } from '@/utils/password-rules';

/** The sign-in server's answers that mean "prove it is you again" when setting a password. */
const REVERIFY_CODES = ['reauthentication_needed', 'current_password_required', 'current_password_invalid'];

/**
 * Setting a password, one question at a time (owner, 27 Dec 2026): a new one, then the same again unless it was showing, because then
 * it was read. No React and nothing kept: the page holds this in memory only. The app's `password_flow.dart` is the same.
 */
export type PasswordTrouble = 'rules' | 'same' | 'weak' | 'differ' | 'code' | 'failed';
export type PasswordFlow = { at: 'new' | 'again' | 'done'; password: string; again: string; trouble: PasswordTrouble | null };

export const startPassword = (): PasswordFlow => ({ at: 'new', password: '', again: '', trouble: null });

export const typePassword = (f: PasswordFlow, typed: string): PasswordFlow => ({ ...f, [f.at === 'again' ? 'again' : 'password']: typed, trouble: null });

/** Continue was pressed. `save` when the server can be asked. */
export function nextPassword(f: PasswordFlow, shown: boolean): { flow: PasswordFlow; save: boolean } {
  if (!passwordRules(f.password, NEW_PASSWORD_MIN_LENGTH).valid) return { flow: { ...f, at: 'new', again: '', trouble: 'rules' }, save: false };
  if (f.at === 'new' && !shown) return { flow: { ...f, at: 'again', again: '', trouble: null }, save: false };
  if (f.at === 'again' && f.again !== f.password) return { flow: { ...f, again: '', trouble: 'differ' }, save: false };
  return { flow: { ...f, trouble: null }, save: true };
}

/** One question back; null leaves the page. */
export const backPassword = (f: PasswordFlow): PasswordFlow | null => (f.at === 'again' ? { ...f, at: 'new', again: '', trouble: null } : null);

export const savedPassword = (): PasswordFlow => ({ ...startPassword(), at: 'done' });

/** The server said no: another password when that is what is wrong; otherwise what was typed stays, for Try again. */
export const refusedPassword = (f: PasswordFlow, trouble: PasswordTrouble): PasswordFlow =>
  trouble === 'same' || trouble === 'weak' ? { ...startPassword(), trouble } : { ...f, trouble };

const NEEDS_CODE = [...REVERIFY_CODES, 'session_not_found', 'session_expired', 'no_authorization', 'bad_jwt'];

/** What the sign-in service's refusal means. */
export function passwordRefusal(code: string | undefined): PasswordTrouble {
  if (code === 'same_password') return 'same';
  if (code === 'weak_password') return 'weak';
  return code && NEEDS_CODE.includes(code) ? 'code' : 'failed';
}
