import { describe, expect, it } from 'vitest';
import { amountOf, feeOf, mostOut, quickAmounts, sumOf, typedAmount, type Terms } from './pay-money';

const percent: Terms = { rate: 0.72, min: 100, feeType: 'RateType.PERCENT', fee: 1.4, flat: 0 }, flat: Terms = { ...percent, feeType: 'RateType.FEE', fee: 50 }, both: Terms = { ...percent, feeType: 'RateType.FUNCTION', fee: 2, flat: 25 };

describe('pay money', () => {
  it('the fee, as the server works it out', () => {
    expect([feeOf(percent, 1000), feeOf(flat, 1000), feeOf(both, 1000), feeOf(both, 5000)]).toEqual([14, 50, 25, 100]);
    expect(feeOf(flat, 0)).toBe(0);
    expect(sumOf(percent, 1000)).toEqual({ amount: 1000, fee: 14, total: 1014, coins: 720, taken: 730.08 });
  });
  it('typed in coins: enough to get them all, and never more than they are worth', () => {
    const buy = amountOf(percent, '500', true, true), out = amountOf(percent, '500', true, false);
    expect([buy, out]).toEqual([694.45, 694.44]);
    expect(buy * percent.rate).toBeGreaterThanOrEqual(500);
    expect(out * percent.rate).toBeLessThanOrEqual(500);
    expect(amountOf({ ...percent, rate: 0.5 }, '500', true, true)).toBe(1000);
    expect(amountOf(percent, '', true, true)).toBe(0);
  });
  it('keeps what is typed a plain amount', () => {
    expect(['1,000', '00500', '12.345', '.5', '1.2.3', 'abc', '0'].map(typedAmount)).toEqual(['1000', '500', '12.34', '0.5', '1.23', '', '0']);
  });
  it('the most that can be taken out leaves nothing owed', () => {
    for (const w of [percent, flat, both]) for (const b of [0, 10, 730.08, 5000, 123.45]) {
      const n = mostOut(w, b);
      expect(n === 0 || sumOf(w, n).taken <= b + 1e-6).toBe(true);
      expect(sumOf(w, n + 1).taken).toBeGreaterThan(b - 1e-6);
    }
    expect(mostOut(percent, 730.08)).toBe(1000);
  });
  it('amounts to tap start small', () => {
    expect(quickAmounts(100)).toEqual([200, 500, 1000, 2000]);
    expect(quickAmounts(500)).toEqual([1000, 5000, 10000]);
    expect(quickAmounts(100, 900)).toEqual([200, 500]);
    expect(quickAmounts(0)).toEqual([2, 5, 10, 20]);
  });
});
