import { describe, expect, it } from 'vitest';
import { isGuessablePin, PIN_LENGTH, pinState } from './pin-rules';

describe('pinState', () => {
  it('walks from empty to ok', () => {
    expect(PIN_LENGTH).toBe(6);
    expect(pinState('')).toBe('empty');
    expect(pinState('48')).toBe('incomplete');
    expect(pinState('48a')).toBe('invalid');
    expect(pinState('4829170')).toBe('invalid');
    expect(pinState('482917')).toBe('ok');
  });

  it('keeps a leading zero', () => {
    expect(pinState('048291')).toBe('ok');
  });

  it('refuses guessable PINs', () => {
    expect(pinState('111111')).toBe('weak');
    expect(pinState('123456')).toBe('weak');
    expect(pinState('012345')).toBe('weak');
    expect(pinState('987654')).toBe('weak');
    expect(pinState('121212')).toBe('weak');
    expect(pinState('123123')).toBe('weak');
  });

  it('does not refuse PINs that only look patterned', () => {
    expect(isGuessablePin('123457')).toBe(false);
    expect(isGuessablePin('112233')).toBe(false);
    expect(isGuessablePin('901234')).toBe(false);
  });
});
