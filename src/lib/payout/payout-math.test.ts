import { describe, expect, it } from 'vitest';
import { charge, perQuestion, prizeEnds, prizes, type PayoutGame } from './payout-math';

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
  it('a question pays its fixed part and the role’s share of what is left', () => {
    expect(perQuestion(duel, 2, true, 'Roles.creator', true)).toBeCloseTo(1.5 + (1 / 2.5) * 41 / 3, 6);
    expect(perQuestion(duel, 2, true, 'Roles.reviewer', false)).toBeCloseTo(1.5 + (1.5 / 2.5) * 41 / 3, 6);
    expect(perQuestion(duel, 2, true, 'Roles.translator', true)).toBe(1.5);
  });
});
