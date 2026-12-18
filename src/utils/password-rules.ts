/**
 * The password rules, once (ACADEMIX_PLAN 5.5). Every screen that checks a password uses these; the
 * app's AcademixPasswordRules is the same.
 *
 * Two lengths on purpose: a NEW password (sign-up, reset, change) must be 8, GoTrue's
 * password_min_length; signing in accepts 6, because accounts made before the minimum was raised
 * still have 6- and 7-character passwords. Never raise SIGN_IN_MIN_LENGTH.
 *
 * Passwords are never written to a state-stack: some stacks persist to the browser's storage.
 */
export const SIGN_IN_MIN_LENGTH = 6;
export const NEW_PASSWORD_MIN_LENGTH = 8;

export type PasswordRules = {
  hasUppercase: boolean;
  hasLowercase: boolean;
  hasNumber: boolean;
  hasSpecialChar: boolean;
  hasMinLength: boolean;
  valid: boolean;
};

export function passwordRules(value: string, minLength: number): PasswordRules {
  const hasUppercase = /[A-Z]/.test(value);
  const hasLowercase = /[a-z]/.test(value);
  const hasNumber = /[0-9]/.test(value);
  const hasSpecialChar = /[^A-Za-z0-9]/.test(value);
  const hasMinLength = value.length >= minLength;
  return {
    hasUppercase,
    hasLowercase,
    hasNumber,
    hasSpecialChar,
    hasMinLength,
    valid: hasUppercase && hasLowercase && hasNumber && hasSpecialChar && hasMinLength,
  };
}

/** The confirm field: nothing typed yet, the same as the password, or not. */
export function confirmState(password: string, confirm: string): 'empty' | 'match' | 'mismatch' {
  if (confirm.length === 0) return 'empty';
  return confirm === password ? 'match' : 'mismatch';
}
