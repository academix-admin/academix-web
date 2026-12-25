import { describe, expect, it } from 'vitest';
import { ADULT_AGE, ageOn, profilePayload, birthdayPickerStart, birthdayState, inviterFormat, likelyCountry, likelyLanguage, startingRole, emailState, filterByText, isSignupEmail, latestSignupBirthday, MIN_SIGNUP_AGE, nameState, phoneState, SIGNUP_STEPS, usernameFormat, USERNAME_MAX } from './signup-rules';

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

  it('sign-up has five steps', () => {
    expect(SIGNUP_STEPS).toBe(5);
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

describe('step 4 (D15: from 5; under 18 needs consent)', () => {
  const today = new Date(2026, 11, 19); // 19 Dec 2026
  it('age counts whole years, the day before a birthday included', () => {
    expect(ageOn(new Date(2021, 11, 19), today)).toBe(5);
    expect(ageOn(new Date(2021, 11, 20), today)).toBe(4);
    expect(ageOn(new Date(2008, 11, 19), today)).toBe(18);
    expect(ageOn(new Date(2008, 11, 20), today)).toBe(17);
  });

  it('too young, minor, adult', () => {
    expect(MIN_SIGNUP_AGE).toBe(5);
    expect(ADULT_AGE).toBe(18);
    expect(birthdayState(null, today)).toBe('initial');
    expect(birthdayState(new Date(2022, 0, 1), today)).toBe('tooYoung');
    expect(birthdayState(new Date(2021, 11, 19), today)).toBe('minor');
    expect(birthdayState(new Date(2008, 11, 20), today)).toBe('minor');
    expect(birthdayState(new Date(2008, 11, 19), today)).toBe('adult');
  });

  it('the picker stops at the latest birthday old enough to sign up', () => {
    const latest = latestSignupBirthday(today);
    expect([latest.getFullYear(), latest.getMonth(), latest.getDate()]).toEqual([2021, 11, 19]);
    expect(birthdayState(latest, today)).toBe('minor');
  });

  it('the wheel opens at the 18th birthday, so Done without scrolling is an adult', () => {
    expect(birthdayState(birthdayPickerStart(today), today)).toBe('adult');
  });
});

describe('what is filled in, not asked', () => {
  const ng = { country_two_iso_code: 'NG' }, bj = { country_two_iso_code: 'BJ' };
  it('the starting role is the lowest offered', () => {
    const student = { roles_level: 1 }, creator = { roles_level: 2 };
    expect(startingRole([creator, student])).toBe(student);
    expect(startingRole([])).toBeNull();
  });
  it('the country comes from the time zone, then the language setting, and only if offered', () => {
    expect(likelyCountry([bj, ng], 'Africa/Lagos', ['en-US'])).toBe(ng);
    expect(likelyCountry([bj, ng], 'Europe/Paris', ['fr', 'fr-BJ'])).toBe(bj);
    expect(likelyCountry([bj, ng], 'Europe/London', ['en-GB'])).toBeNull();
    expect(likelyCountry([bj], 'Africa/Lagos', [])).toBe(bj);
  });
  it('the language is the one they are reading in', () => {
    const fr = { language_code: 'FR' };
    expect(likelyLanguage([{ language_code: 'EN' }, fr], 'fr')).toBe(fr);
    expect(likelyLanguage([fr], 'en')).toBeNull();
  });
});

describe('step 3, who invited you', () => {
  it('an inviter is a valid username that is not your own', () => {
    expect(inviterFormat('', '@me')).toBe('initial');
    expect(inviterFormat('Ada', '@me')).toBe('invalid');
    expect(inviterFormat('me', '@me')).toBe('self');
    expect(inviterFormat('ada', '@me')).toBe('ok');
  });
});

describe('step 7 (the profile to create)', () => {
  const answers = {
    currentStep: 7, fullName: '  Obi   Ada ', email: 'ada@example.com', phoneNumber: '+2348012345678', username: '@ada',
    birthday: new Date('2000-01-02T00:00:00.000Z'), gender: 'Female',
    language: { language_id: 'en', language_identity: 'English', language_code: 'en' },
    country: { country_id: 'ng', country_identity: 'Nigeria', country_image: null, country_phone_code: '+234', country_phone_digit: 10, country_two_iso_code: 'NG' },
    role: { roles_id: 'student', roles_checker: '', roles_level: 1, roles_created_at: '', roles_buy_in: null, roles_identity: 'Student', roles_perks: [] },
    referral: null, verification: '', provider: null, authUserId: null,
  };

  it('keeps the PIN a string, so a leading 0 survives', () => {
    const p = profilePayload(answers, '048291');
    expect(p?.users_pin).toBe('048291');
    expect(p?.users_names).toBe('Obi Ada');
    expect(p?.users_sex).toBe('Gender.female');
    expect(p?.users_referred_id).toBeNull();
  });

  it('is null while an answer or the PIN is missing (a reload forgets the PIN)', () => {
    expect(profilePayload(answers, '')).toBeNull();
    expect(profilePayload({ ...answers, role: null }, '048291')).toBeNull();
  });
});
