import { describe, expect, it } from 'vitest';
import { confirmState, NEW_PASSWORD_MIN_LENGTH, passwordRules, SIGN_IN_MIN_LENGTH } from './password-rules';

describe('passwordRules', () => {
  it('sign-in stays at 6; a new password needs 8', () => {
    expect(SIGN_IN_MIN_LENGTH).toBe(6);
    expect(NEW_PASSWORD_MIN_LENGTH).toBe(8);
    expect(passwordRules('Ab1!xyz', SIGN_IN_MIN_LENGTH).valid).toBe(true);
    expect(passwordRules('Ab1!xyz', NEW_PASSWORD_MIN_LENGTH).valid).toBe(false);
    expect(passwordRules('Ab1!xyzw', NEW_PASSWORD_MIN_LENGTH).valid).toBe(true);
  });

  it('reports each rule on its own', () => {
    expect(passwordRules('', 8)).toEqual({
      hasUppercase: false, hasLowercase: false, hasNumber: false, hasSpecialChar: false, hasMinLength: false, valid: false,
    });
    expect(passwordRules('abc', 8).hasLowercase).toBe(true);
    expect(passwordRules('a b', 8).hasSpecialChar).toBe(true);
  });
});

describe('confirmState', () => {
  it('empty, match or mismatch', () => {
    expect(confirmState('Abcdef1!', '')).toBe('empty');
    expect(confirmState('Abcdef1!', 'Abcdef1!')).toBe('match');
    expect(confirmState('Abcdef1!', 'Abcdef1')).toBe('mismatch');
  });
});
