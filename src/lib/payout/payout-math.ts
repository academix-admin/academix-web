/**
 * What a game pays, worked out as the server does it (reward_pool_quiz for the players, pay_pool_quiz for the people whose questions were
 * used), so the Payout page shows what will happen. Change those and this together; payout-math.test.ts holds the examples.
 */
export interface PayoutGame {
  challenge_identity: string; challenge_price: number; challenge_question_count: number;
  challenge_top_share: number; challenge_mid_share: number; challenge_bot_share: number;
  challenge_creator_share: number; challenge_reviewer_share: number; challenge_role_share: Record<string, number> | null;
  /** _prizes_01: the percent of the prize money that goes to the top places, and each role's percent of a question's part. Null: as it was before. */
  challenge_ladder?: number | null; challenge_maker_percent?: Record<string, number> | null;
  challenge_min_participants: number; challenge_max_participants: number; challenge_development_charge: number;
}
export interface PayoutMode { game_mode_id: string; game_mode_checker: string; game_mode_identity: string; challenge_options: PayoutGame[] }

/** The part Academix takes from the smallest games, in percent: with few players it takes less, so the prizes are covered. */
const SMALL: Record<number, number> = { 6: 2.38, 7: 4.76, 8: 9.52, 9: 14.28 }, SMALL_LADDER: Record<number, number> = { 6: 10, 7: 13, 8: 16, 9: 18 };
/** What is kept from all the entries, before the question makers are paid from it. */
export const charge = (g: PayoutGame, players: number, duel: boolean) =>
  duel ? g.challenge_price * 2 - (g.challenge_top_share + g.challenge_mid_share) : (players * g.challenge_price * ((g.challenge_ladder != null ? SMALL_LADDER : SMALL)[players] ?? g.challenge_development_charge)) / 100;

/** The last place that wins the first, second and third prize. Everyone after `third` shares what is left. */
export function prizeEnds(players: number, least: number): { first: number; second: number; third: number } {
  const winners = Math.max(3, Math.min(Math.ceil((3 * players) / Math.max(least, 10)), players)), each = Math.ceil(winners / 3), over = winners % 3;
  return { first: each - (over ? 1 : 0), second: each * 2 - (over === 1 ? 1 : 0), third: winners };
}

/** The ladder (_prize_ladder): a tenth of the entry for everyone, `part` percent to the top (half, a third, a quarter... of the first), the rest by place. */
export function ladder(players: number, price: number, part: number, kept: number): number[] {
  const money = players * price - kept, least = Math.floor(price * 0.1), places = Array.from({ length: players }, (_, i) => i + 1);
  const steps = places.reduce((a, i) => a + 1 / i, 0), climb = money * (1 - part / 100) - players * least;
  return places.map((i) => Math.floor(least + (climb * (players - i + 1)) / ((players * (players + 1)) / 2) + (money * part) / 100 / (i * steps) + 1e-9));
}

/** What each place wins, first place first. */
export function prizes(g: PayoutGame, players: number, duel: boolean): number[] {
  if (duel) return [g.challenge_top_share, g.challenge_mid_share];
  if (g.challenge_ladder != null) return ladder(players, g.challenge_price, g.challenge_ladder, charge(g, players, false));
  const { first, second, third } = prizeEnds(players, g.challenge_min_participants);
  const set = Array.from({ length: third }, (_, i) => (i < first ? g.challenge_top_share : i < second ? g.challenge_mid_share : g.challenge_bot_share));
  const left = Math.max(0, players * g.challenge_price - charge(g, players, false) - set.reduce((a, b) => a + b, 0)), rest = players - third, weights = (rest * (rest + 1)) / 2;
  return [...set, ...Array.from({ length: rest }, (_, i) => (left * (rest - i)) / weights)];
}

/** What someone in a role earns for one question of theirs in one game: the fixed part, and their role's share of what is left. */
export function perQuestion(g: PayoutGame, players: number, duel: boolean, role: string, wrote: boolean): number {
  const shares = g.challenge_role_share ?? {}, all = Object.values(shares).reduce((a, b) => a + (b || 0), 0);
  const left = Math.max(0, charge(g, players, duel) - g.challenge_question_count * (g.challenge_creator_share + g.challenge_reviewer_share));
  const base = wrote ? g.challenge_creator_share : g.challenge_reviewer_share, pays = g.challenge_maker_percent;
  // Checking one is paid two thirds of writing one.
  if (pays) return base + ((pays[role] ?? pays['Roles.creator'] ?? 0) / (wrote ? 100 : 150)) * (left / g.challenge_question_count);
  return base + (all > 0 ? ((shares[role] ?? 0) / all) * left / g.challenge_question_count : 0);
}
