import { describe, expect, it } from 'vitest';
import { emailState, filterByText, isSignupEmail, nameState, phoneState, SIGNUP_STEPS, usernameFormat, USERNAME_MAX } from './signup-rules';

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

describe('step 3', () => {
  it('a phone is digits only, exactly the country length', () => {
    expect(phoneState('', 10)).toBe('initial');
    expect(phoneState('801234', 10)).toBe('short');
    expect(phoneState('80123456789', 10)).toBe('short');
    expect(phoneState('80-1234567', 10)).toBe('invalid');
    expect(phoneState('8012345678', 10)).toBe('valid');
  });

  it('a username is lowercase letters, numbers, . and _, up to 30', () => {
    expect(usernameFormat('')).toBe('initial');
    for (const ok of ['ada', 'ada_obi', 'ada.obi2', 'a'.repeat(USERNAME_MAX)]) expect(usernameFormat(ok)).toBe('ok');
    for (const bad of ['Ada', 'ada obi', 'ada-obi', 'ada@x.co', 'a'.repeat(USERNAME_MAX + 1)]) expect(usernameFormat(bad)).toBe('invalid');
  });
});
