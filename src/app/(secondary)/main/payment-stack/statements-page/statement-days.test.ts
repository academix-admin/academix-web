import { describe, expect, it } from 'vitest';
import { MOST_DAYS, daysIn, daysOf, isEmail } from './statement-days';

const on = (s: string) => new Date(`${s}T10:00:00`);
describe('statement days', () => {
  it('each choice, today counted', () => {
    const now = on('2026-12-27');
    expect(daysOf('month', {}, now)).toEqual({ from: '2026-12-01', to: '2026-12-27' });
    expect(daysOf('last', {}, now)).toEqual({ from: '2026-11-01', to: '2026-11-30' });
    expect(daysOf('m3', {}, now)).toEqual({ from: '2026-09-28', to: '2026-12-27' });
    expect(daysOf('m12', {}, now)).toEqual({ from: '2025-12-28', to: '2026-12-27' });
    expect(daysOf(null, {}, now)).toBeNull();
  });
  it('short months, a new year and a leap year', () => {
    expect(daysOf('m3', {}, on('2026-05-31'))).toEqual({ from: '2026-03-01', to: '2026-05-31' });
    expect(daysOf('last', {}, on('2027-01-05'))).toEqual({ from: '2026-12-01', to: '2026-12-31' });
    for (const d of ['2028-02-29', '2028-12-31', '2026-12-27', '2027-03-01']) expect(daysIn(daysOf('m12', {}, on(d))!)).toBeLessThanOrEqual(MOST_DAYS);
  });
  it('days they pick', () => {
    expect(daysOf('own', { from: '2026-01-05' })).toBeNull();
    expect(daysOf('own', { from: '2026-02-05', to: '2026-01-05' })).toBeNull();
    expect(daysOf('own', { from: '2025-01-01', to: '2026-01-05' })).toBeNull();
    expect(daysOf('own', { from: '2026-01-05', to: '2026-01-05' })).toEqual({ from: '2026-01-05', to: '2026-01-05' });
  });
  it('an address', () => { expect(isEmail(' ada@mail.example.com ')).toBe(true); for (const x of ['ada', 'ada@x', 'a b@x.com', 'a@x.com,b@y.com', 'a@.com']) expect(isEmail(x)).toBe(false); });
});
