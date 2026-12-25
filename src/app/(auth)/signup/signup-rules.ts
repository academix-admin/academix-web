/**
 * Sign-up's rules, with no React and no network (pair E5, ACADEMIX_PLAN 5.5). Each step adds its own
 * here; `signup-rules.test.ts` covers them. The app's UserSignUpViewModel has the same rules.
 */

import type { SignupState } from '@/lib/stacks/signup-stack';
import { formatDateToDBString, treatSpaces } from '@/utils/textUtils';

/** Five pages (Part X, row 8): the starting role is not a question, and who invited you is asked on step 3. */
export const SIGNUP_STEPS = 5;

/** A full name is 4 or more characters once trimmed (surname first, then other names). */
export function nameState(name: string): 'initial' | 'short' | 'valid' {
  const trimmed = name.trim();
  if (trimmed.length === 0) return 'initial';
  return trimmed.length > 3 ? 'valid' : 'short';
}

export function isSignupEmail(value: string): boolean {
  return /^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$/.test(value.trim());
}

/** Shown only once something is typed: nothing yet, a valid email, or not one. */
export function emailState(value: string): 'initial' | 'invalid' | 'valid' {
  if (value.trim().length === 0) return 'initial';
  return isSignupEmail(value) ? 'valid' : 'invalid';
}

/**
 * Step 2's picker search: items with any of their texts containing the query, any case. An empty query
 * keeps all. A country is found by its name, phone code or ISO code; a language by its name or code
 * (the app's countryMatches / languageMatches).
 */
export function filterByText<T>(items: T[], query: string, texts: (item: T) => string[]): T[] {
  const q = query.trim().toLowerCase();
  if (!q) return items;
  return items.filter((item) => texts(item).some((text) => text.toLowerCase().includes(q)));
}

/** Step 3: digits only, exactly the country's length. */
export function phoneState(digits: string, length: number): 'initial' | 'invalid' | 'short' | 'valid' {
  if (digits.length === 0) return 'initial';
  if (!/^\d+$/.test(digits)) return 'invalid';
  return digits.length === length ? 'valid' : 'short';
}

export const USERNAME_MAX = 30;

/** Step 3: lowercase letters, numbers, . and _, up to 30 (the server still checks it is free). */
export function usernameFormat(value: string): 'initial' | 'invalid' | 'ok' {
  if (value.length === 0) return 'initial';
  return value.length <= USERNAME_MAX && /^[a-z0-9._]+$/.test(value) ? 'ok' : 'invalid';
}

/** Step 4: sign-up from 5; under 18 needs a parent's or guardian's consent (D15); cash play is 18+ (D8). */
export const MIN_SIGNUP_AGE = 5;
export const ADULT_AGE = 18;

/** Whole years between `birthday` and `today`. */
export function ageOn(birthday: Date, today: Date): number {
  let age = today.getFullYear() - birthday.getFullYear();
  const beforeBirthday =
    today.getMonth() < birthday.getMonth() || (today.getMonth() === birthday.getMonth() && today.getDate() < birthday.getDate());
  if (beforeBirthday) age -= 1;
  return age;
}

export function birthdayState(birthday: Date | null, today: Date): 'initial' | 'tooYoung' | 'minor' | 'adult' {
  if (!birthday || Number.isNaN(birthday.getTime())) return 'initial';
  const age = ageOn(birthday, today);
  if (age < MIN_SIGNUP_AGE) return 'tooYoung';
  return age < ADULT_AGE ? 'minor' : 'adult';
}

/** The latest birthday that is old enough to sign up today. */
export function latestSignupBirthday(today: Date): Date {
  const d = new Date(today);
  d.setFullYear(d.getFullYear() - MIN_SIGNUP_AGE);
  return d;
}

/** Where the birthday wheel starts when nothing is chosen yet: the 18th birthday (most people are adults). */
export function birthdayPickerStart(today: Date): Date {
  const d = new Date(today);
  d.setFullYear(d.getFullYear() - ADULT_AGE);
  return d;
}

/** Everyone starts at the first rung (roles are earned: Part VIII §3), so nobody is asked: the lowest role offered. */
export function startingRole<T extends { roles_level: number }>(offered: T[]): T | null {
  return offered.reduce<T | null>((low, r) => (low === null || r.roles_level < low.roles_level ? r : low), null);
}

/** Time zones of the countries sign-up offers. Lagos also covers Benin in some browsers; the page shows the guess. */
const ZONES: Record<string, string> = {
  'Africa/Lagos': 'NG', 'Africa/Porto-Novo': 'BJ', 'Africa/Douala': 'CM', 'Africa/Niamey': 'NE', 'Africa/Abidjan': 'CI',
  'Africa/Dakar': 'SN', 'Africa/Bamako': 'ML', 'Africa/Lome': 'TG', 'Africa/Ouagadougou': 'BF', 'Africa/Bissau': 'GW', 'Africa/Kigali': 'RW',
};

/** Step 2 starts filled in: the country of the phone's time zone, else of its language setting ("en-NG"), if offered. */
export function likelyCountry<T extends { country_two_iso_code: string }>(offered: T[], timeZone: string, locales: readonly string[]): T | null {
  const codes = [ZONES[timeZone], ...locales.map((l) => l.split('-').pop()?.toUpperCase())];
  for (const code of codes) {
    const found = code && offered.find((c) => c.country_two_iso_code === code);
    if (found) return found;
  }
  return offered.length === 1 ? offered[0] : null;
}

/** Step 2: the language they are reading the page in. */
export function likelyLanguage<T extends { language_code: string }>(offered: T[], lang: string): T | null {
  return offered.find((l) => l.language_code.toLowerCase() === lang.toLowerCase()) ?? null;
}

/** Step 3, optional: an inviter's username, checked like your own, and never your own. */
export function inviterFormat(value: string, ownUsername: string): 'initial' | 'invalid' | 'self' | 'ok' {
  const format = usernameFormat(value);
  if (format !== 'ok') return format;
  return `@${value}` === ownUsername ? 'self' : 'ok';
}

/** The profile fields account creation sends (`/api/create-user` and `/api/create-oauth-user`). */
export type ProfilePayload = {
  users_phone: string;
  users_dob: string;
  users_sex: 'Gender.male' | 'Gender.female';
  users_username: string;
  users_names: string;
  country_id: string;
  language_id: string;
  users_referred_id: string | null;
  roles_id: string;
  users_pin: string;
};

/**
 * Step 5: the answers and the PIN as the profile to create, or null while any answer is missing (a
 * reload forgets the PIN; the flow then asks again). The PIN stays a string: "048291" keeps its 0.
 */
export function profilePayload(signup: SignupState, pin: string): ProfilePayload | null {
  if (!signup.phoneNumber || !signup.birthday || !signup.gender || !signup.username || !signup.fullName
    || !signup.country || !signup.language || !signup.role || !pin) return null;
  return {
    users_phone: signup.phoneNumber,
    users_dob: formatDateToDBString(signup.birthday),
    users_sex: signup.gender === 'Male' ? 'Gender.male' : 'Gender.female',
    users_username: signup.username,
    users_names: treatSpaces(signup.fullName),
    country_id: signup.country.country_id,
    language_id: signup.language.language_id,
    users_referred_id: signup.referral?.users_id ?? null,
    roles_id: signup.role.roles_id,
    users_pin: pin,
  };
}
