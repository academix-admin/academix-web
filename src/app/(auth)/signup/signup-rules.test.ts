import { describe, expect, it } from 'vitest';
import { emailState, isSignupEmail, nameState, SIGNUP_STEPS } from './signup-rules';

describe('step 1', () => {
  it('a full name needs 4 or more letters once trimmed', () => {
    expect(nameState('')).toBe('initial');
    expect(nameState('   ')).toBe('initial');
    expect(nameState('Obi')).toBe('short');
    expect(nameState('  Ob  ')).toBe('short');
    expect(nameState('Obi Ada')).toBe('valid');
  });

  it('an email has a name, an @, a domain and a 2+ letter ending', () => {
    for (const ok of ['ada@example.com', 'a.b+c@mail.co', ' ada@example.ng ']) expect(isSignupEmail(ok)).toBe(true);
    for (const bad of ['ada', 'ada@', 'ada@example', 'ada@example.c', 'a da@example.com']) expect(isSignupEmail(bad)).toBe(false);
  });

  it('email state stays quiet until something is typed', () => {
    expect(emailState('')).toBe('initial');
    expect(emailState('ada@')).toBe('invalid');
    expect(emailState('ada@example.com')).toBe('valid');
  });

  it('sign-up has seven steps', () => {
    expect(SIGNUP_STEPS).toBe(7);
  });
});
