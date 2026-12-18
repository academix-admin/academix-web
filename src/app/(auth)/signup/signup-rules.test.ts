import { describe, expect, it } from 'vitest';
import { emailState, filterByText, isSignupEmail, nameState, SIGNUP_STEPS } from './signup-rules';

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

describe('step 2', () => {
  const countries = [
    { n: 'Nigeria', code: '+234', iso: 'NG' },
    { n: 'Niger', code: '+227', iso: 'NE' },
    { n: 'Ghana', code: '+233', iso: 'GH' },
  ];
  const texts = (c: (typeof countries)[number]) => [c.n, c.code, c.iso];
  it('finds a country by name, phone code or ISO code, any case; empty keeps all', () => {
    expect(filterByText(countries, 'NIG', texts).map((x) => x.n)).toEqual(['Nigeria', 'Niger']);
    expect(filterByText(countries, '+234', texts).map((x) => x.n)).toEqual(['Nigeria']);
    expect(filterByText(countries, 'gh', texts).map((x) => x.n)).toEqual(['Ghana']);
    expect(filterByText(countries, '', texts)).toHaveLength(3);
    expect(filterByText(countries, 'zz', texts)).toEqual([]);
  });
});
