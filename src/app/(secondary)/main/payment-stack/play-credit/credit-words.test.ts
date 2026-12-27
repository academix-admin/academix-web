import { describe, expect, it } from 'vitest';
import { creditFrom, firstToGo, timeLeft } from './credit-words';

describe('a play credit in words', () => {
  it('every source the server writes has a name, and none shows its code word', () => {
    for (const [source, kind] of [['LEVEL', 'level'], ['FIRST', 'first'], ['REPORT', 'report'], ['REFERRAL', 'invite'], ['GIFT', 'gift'], ['GROUP', 'group'], ['ADVERT', 'advert'], ['HUNT', 'hunt'], ['LABEL', 'label']]) expect(creditFrom({ source, description: source })).toEqual({ kind, name: null });
    expect(creditFrom({ source: null, description: 'INVITE' }).kind).toBe('invite');
    expect(creditFrom({ source: null, description: 'USER CODE' }).kind).toBe('change');
    expect(creditFrom({ source: null, description: null })).toEqual({ kind: 'reward', name: null });
    expect(creditFrom({ source: null, description: 'WELCOME2026' })).toEqual({ kind: 'reward', name: 'WELCOME2026' });
    expect(creditFrom({ source: 'NEW', description: 'Easter gift' }).name).toBe('Easter gift');
  });
  it('time left in the unit that matters', () => {
    const now = Date.parse('2026-12-27T10:00:00Z'), at = (h: number) => new Date(now + h * 36e5).toISOString();
    expect(timeLeft(null, now)).toEqual({ say: 'none' });
    expect(timeLeft(at(0.2), now)).toEqual({ say: 'hours', n: 1, soon: true });
    expect(timeLeft(at(47), now)).toEqual({ say: 'days', n: 1, soon: true });
    expect(timeLeft(at(24 * 6), now)).toEqual({ say: 'days', n: 6, soon: false });
    expect(timeLeft(at(24 * 20), now)).toEqual({ say: 'date', soon: false });
  });
  it('what has to be used first', () => {
    const c = (expires: string | null, remaining: number) => ({ expires, remaining });
    expect(firstToGo([c(null, 5)])).toBeNull();
    expect(firstToGo([c('2027-01-02T12:00:00', 9), c('2026-12-29T09:00:00', 100), c('2026-12-29T15:00:00', 50), c(null, 5)])).toEqual({ at: '2026-12-29T09:00:00', amount: 150 });
  });
});
