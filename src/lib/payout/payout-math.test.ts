import { describe, expect, it } from 'vitest';
import { charge, ladder, perQuestion, prizeEnds, prizes, type PayoutGame } from './payout-math';

const game = (more: Partial<PayoutGame>): PayoutGame => ({ challenge_identity: 'MINI', challenge_price: 700, challenge_question_count: 10, challenge_top_share: 1400, challenge_mid_share: 1200, challenge_bot_share: 1000, challenge_creator_share: 2, challenge_reviewer_share: 2, challenge_role_share: { 'Roles.creator': 1, 'Roles.reviewer': 1.5 }, challenge_min_participants: 6, challenge_max_participants: 1000, challenge_development_charge: 20, ...more });
const duel = game({ challenge_price: 300, challenge_question_count: 3, challenge_top_share: 450, challenge_mid_share: 100, challenge_creator_share: 1.5, challenge_reviewer_share: 1.5 });
const sum = (n: number[]) => n.reduce((a, b) => a + b, 0);

describe('what a game pays', () => {
  it('one against one: two prizes, the rest is the charge', () => {
    expect(prizes(duel, 2, true)).toEqual([450, 100]);
    expect(charge(duel, 2, true)).toBe(50);
  });
  it('the prize places, as reward_pool_quiz cuts them', () => {
    expect(prizeEnds(6, 6)).toEqual({ first: 1, second: 2, third: 3 });
    expect(prizeEnds(11, 6)).toEqual({ first: 1, second: 3, third: 4 });    // 4 winners: one first, two second, one third
    expect(prizeEnds(15, 6)).toEqual({ first: 1, second: 4, third: 5 });   // 5 winners: one, three, one
    expect(prizeEnds(20, 6)).toEqual({ first: 2, second: 4, third: 6 });
    expect(prizeEnds(100, 30)).toEqual({ first: 3, second: 7, third: 10 });
  });
  it('every coin after the charge goes to the players, never less for a higher place', () => {
    for (const n of [6, 7, 9, 10, 11, 57, 1000]) {
      const all = prizes(game({}), n, false);
      expect(all).toHaveLength(n);
      expect(sum(all)).toBeCloseTo(n * 700 - charge(game({}), n, false), 4);
      expect(all.slice(prizeEnds(n, 6).third).every((x, i, a) => i === 0 || x <= a[i - 1])).toBe(true);
    }
  });
  it('the ladder pays what the server paid in _prizes_01_ladder.test.sql', () => {
    const g = game({ challenge_ladder: 30, challenge_maker_percent: { 'Roles.creator': 12, 'Roles.reviewer': 13 } });
    expect(prizes(g, 10, false)).toEqual([1229, 883, 729, 623, 535, 458, 386, 317, 250, 185]);
    expect(perQuestion(g, 10, false, 'Roles.creator', true) * 10).toBeCloseTo(183.2, 6);
    expect(perQuestion(g, 10, false, 'Roles.reviewer', false) * 10).toBeCloseTo(137.87, 2);
    expect(perQuestion(g, 10, false, 'Roles.translator', true)).toBe(perQuestion(g, 10, false, 'Roles.creator', true));
  });
  it('the ladder: every place wins more than the next, the last something, never more than came in', () => {
    for (const [price, part] of [[700, 30], [980, 50], [1400, 75]]) for (const n of [6, 10, 30, 100, 1000]) {
      const kept = n * price * 0.2, all = ladder(n, price, part, kept);
      expect(sum(all)).toBeLessThanOrEqual(n * price - kept);
      expect(all[n - 1]).toBeGreaterThanOrEqual(price * 0.1);
      expect(all.every((x, i) => i === 0 || x <= all[i - 1])).toBe(true);
    }
  });
  it('a question pays its fixed part and the role’s share of what is left', () => {
    expect(perQuestion(duel, 2, true, 'Roles.creator', true)).toBeCloseTo(1.5 + (1 / 2.5) * 41 / 3, 6);
    expect(perQuestion(duel, 2, true, 'Roles.reviewer', false)).toBeCloseTo(1.5 + (1.5 / 2.5) * 41 / 3, 6);
    expect(perQuestion(duel, 2, true, 'Roles.translator', true)).toBe(1.5);
  });
});
