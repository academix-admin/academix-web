/**
 * A phone number and the WhatsApp code that proves it (_phone_01), with no React and no server. The app's lib/features/phone/phone_rules.dart
 * is the same.
 */
export type PhoneCountry = { country_id: string; country_identity: string; country_phone_code: string; country_phone_digit: number; country_two_iso_code: string };
export type PhoneState = { on: boolean; proved: boolean; fixed: boolean; waiting: { phone: string; again_in: number; read_at: number } | null };

/** What the server says to sending or checking a code. Anything it does not know is `failed`. */
const SAYS = ['sent', 'proved', 'soon', 'many', 'later', 'down', 'off', 'invalid', 'fixed', 'wrong', 'expired', 'taken', 'not_signed_in'] as const;
export type PhoneSays = (typeof SAYS)[number] | 'failed';
export const readSays = (status: unknown): PhoneSays => SAYS.find((s) => `Phone.${s}` === status) ?? 'failed';

const digitsOf = (s: string) => s.replace(/\D/g, '');

/**
 * What was typed or pasted, as the digits after the country's code: "0803 123 4567", "+234 803 123 4567" and "8031234567" are one number.
 * Cut to the country's length, so the field never holds more than a number.
 */
export function localDigits(typed: string, country: PhoneCountry): string {
  let d = digitsOf(typed);
  const code = digitsOf(country.country_phone_code), length = Number(country.country_phone_digit);
  if (d.length > length && d.startsWith(code)) d = d.slice(code.length);
  if (d.length > length && d.startsWith('0')) d = d.slice(1);
  return d.slice(0, length);
}
export const wholeNumber = (local: string, country: PhoneCountry) => `+${digitsOf(country.country_phone_code)}${local}`;
export const isWhole = (local: string, country: PhoneCountry | null) => !!country && local.length === Number(country.country_phone_digit);

/** The country a saved number belongs to: the longest code it starts with, when its length fits. */
export function countryOf(phone: string, countries: PhoneCountry[]): PhoneCountry | null {
  const d = digitsOf(phone);
  return countries.filter((c) => { const code = digitsOf(c.country_phone_code); return d.startsWith(code) && d.length === code.length + Number(c.country_phone_digit); })
    .sort((a, b) => digitsOf(b.country_phone_code).length - digitsOf(a.country_phone_code).length)[0] ?? null;
}
