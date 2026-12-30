import { describe, expect, it } from 'vitest';
import { countryOf, isWhole, localDigits, readSays, wholeNumber, type PhoneCountry } from './phone-rules';

const c = (code: string, digits: number, iso: string): PhoneCountry => ({ country_id: iso, country_identity: iso, country_phone_code: code, country_phone_digit: digits, country_two_iso_code: iso });
const NG = c('+234', 10, 'NG'), RW = c('+250', 9, 'RW'), SHORT = c('+25', 10, 'XX');

describe('a phone number', () => {
  it('is the same number however it is written', () => {
    for (const typed of ['8031234567', '08031234567', '+234 803 123 4567', '234-803-123-4567', '+23408031234567']) expect(localDigits(typed, NG)).toBe('8031234567');
    expect(wholeNumber('8031234567', NG)).toBe('+2348031234567');
  });
  it('keeps what is being typed and never grows past the length', () => {
    expect(localDigits('0803', NG)).toBe('0803');
    expect(localDigits('803123456789', NG)).toBe('8031234567');
    expect(localDigits('23480', NG)).toBe('23480');
    expect([isWhole('803123456', NG), isWhole('8031234567', NG), isWhole('8031234567', null)]).toEqual([false, true, false]);
  });
  it('belongs to the country with the longest code that fits', () => {
    expect(countryOf('+250788123456', [NG, SHORT, RW])).toBe(RW);
    expect(countryOf('+2348031234567', [NG, RW])).toBe(NG);
    expect(countryOf('', [NG])).toBeNull();
    expect(countryOf('+447700900123', [NG, RW])).toBeNull();
  });
  it('reads what the server says, and nothing else', () => {
    expect([readSays('Phone.sent'), readSays('Phone.taken'), readSays('sent'), readSays(undefined)]).toEqual(['sent', 'taken', 'failed', 'failed']);
  });
});
