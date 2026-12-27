// The sums of a top up and a withdrawal, apart from the page (pay-money.test.ts). The server works them out again and its answer stands
// (handle_user_payment, calculate_amount_with_fee); these are the same rules, so what is shown is what happens.

/** One currency's terms: coins for 1 of it, the least to send, and its fee. */
export type Terms = { rate: number; min: number; feeType: string; fee: number; flat: number };
/** In the currency: `amount` (what buys coins, or what arrives), `fee`, `total` (amount and fee). In coins: `coins` (for the amount), `taken` (with the fee). */
export type Sum = { amount: number; fee: number; total: number; coins: number; taken: number };

export const cents = (n: number) => Math.round((n + 1e-9) * 100) / 100;
export const feeOf = ({ feeType, fee, flat }: Terms, amount: number) =>
  amount <= 0 ? 0 : feeType === 'RateType.PERCENT' ? (amount * fee) / 100 : feeType === 'RateType.FEE' ? fee : feeType === 'RateType.FUNCTION' ? Math.max(flat, (amount * fee) / 100) : 0;

export function sumOf(terms: Terms, amount: number): Sum {
  const fee = cents(feeOf(terms, amount));
  return { amount, fee, total: cents(amount + fee), coins: cents(amount * terms.rate), taken: cents((amount + fee) * terms.rate) };
}

/** What was typed, as an amount of the currency. Typed in coins: enough to get them all, or no more than they are worth. */
export function amountOf(terms: Terms, typed: string, inCoins: boolean, buy: boolean): number {
  const n = Number(typed) || 0;
  if (!inCoins) return cents(n);
  if (!terms.rate || n <= 0) return 0;
  const exact = (n / terms.rate) * 100;
  return (buy ? Math.ceil(exact - 1e-6) : Math.floor(exact + 1e-6)) / 100;
}

/** Digits, one point, two places after it. */
export function typedAmount(v: string): string {
  const [whole, ...rest] = v.replace(/,/g, '').replace(/[^\d.]/g, '').split('.');
  const front = whole.replace(/^0+(?=\d)/, '').slice(0, 9);
  return rest.length ? `${front || '0'}.${rest.join('').slice(0, 2)}` : front;
}

/** The most that can be taken out of `balance` coins, in whole units of the currency. */
export function mostOut(terms: Terms, balance: number): number {
  if (!terms.rate) return 0;
  const worth = balance / terms.rate, byShare = worth / (1 + terms.fee / 100);
  const most = terms.feeType === 'RateType.PERCENT' ? byShare : terms.feeType === 'RateType.FEE' ? worth - terms.fee : terms.feeType === 'RateType.FUNCTION' ? Math.min(byShare, worth - terms.flat) : worth;
  let n = Math.max(0, Math.floor(most + 1e-6));
  while (n > 0 && sumOf(terms, n).taken > balance + 1e-6) n--;
  return n;
}

/** Round amounts to tap, from the least that can be sent: small enough to try, then steps up. */
export function quickAmounts(min: number, most = Infinity): number[] {
  const round = (n: number) => { const p = 10 ** Math.floor(Math.log10(n)), d = n / p; return (d <= 1 ? 1 : d <= 2 ? 2 : d <= 5 ? 5 : 10) * p; };
  const from = Math.max(min, 1);
  return [...new Set([2, 5, 10, 20].map((x) => round(from * x)))].filter((n) => n >= min && n <= most);
}
