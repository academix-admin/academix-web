import { describe, expect, it } from 'vitest';
import { streakNow } from './daily-streaks';

const day = (s: string, n = 0, full = false) => ({ dailyStreaksStatus: s, dailyStreaksCreatedAt: n ? '2026-12-31' : undefined, dailyStreaksCount: n, dailyStreaksReached: full });

describe('the streak they are on now', () => {
  it('a missed day starts again, whatever the week held before it', () => expect(streakNow([day('saved', 7), day('saved', 8), day('saved', 9), day('missed'), day('today', 1), day('future')])).toBe(1));
  it('today not kept yet: yesterday still stands', () => expect(streakNow([day('saved', 8), day('today'), day('future')])).toBe(8));
  it('today not kept and yesterday missed: none', () => expect(streakNow([day('saved', 8), day('missed'), day('today')])).toBe(0));
  it('a full streak yesterday: a new one today', () => { expect(streakNow([day('saved', 28, true), day('today')])).toBe(0); expect(streakNow([day('saved', 28, true), day('today', 1)])).toBe(1); });
  it('the first day of the week', () => { expect(streakNow([day('today', 12), day('future')])).toBe(12); expect(streakNow([day('today'), day('future')])).toBe(0); expect(streakNow([])).toBe(0); });
});
