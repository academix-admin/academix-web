// What one transaction is, in plain facts, apart from how it is drawn (tx-words.test.ts). The words are keys: the row translates them.
import type { PaymentDetails } from '@/models/payment-details';
import type { TransactionModel } from '@/models/transaction-model';

export type TxState = 'done' | 'pending' | 'returned' | 'failed' | 'cancelled' | 'unknown';
export type TxPicture = 'top_up' | 'withdraw' | 'entry' | 'earned' | 'given' | 'spent';
export type TxFacts = { name: string; picture: TxPicture; sign: 1 | -1 | 0; amount: number; state: TxState; via: string | null };

const STATE: Record<string, TxState> = { success: 'done', pending: 'pending', failed: 'failed', cancelled: 'cancelled' };
const stateOf = (s?: string | null): TxState => STATE[(s ?? '').replace('TransactionStatus.', '')] ?? 'unknown';
const ends = (n?: string | null) => (n && n.length >= 4 ? `\u00a0••••\u00a0${n.slice(-4)}` : '');

/**
 * `participation` is money coming IN: with a quiz it is a prize or a writer's pay, without one a reward, an invite or something returned.
 * `quiz` is money going OUT: with a quiz its entry, without one an advert, a gift code or a prize someone put up. An entry given back is
 * marked failed by the server (_quiz_02) and reads Returned. A withdrawal's amount is everything that leaves the balance, the fee too.
 */
export function txFacts(x: TransactionModel): TxFacts {
  const from = x.paymentProfileSenderDetails, to = x.paymentProfileReceiverDetails, inQuiz = !!x.poolsId;
  const sent = Math.abs(Number(x.transactionSenderAmount) || 0), got = Math.abs(Number(x.transactionReceiverAmount) || 0), fee = Math.abs(Number(x.transactionFee) || 0);
  const facts = (name: string, picture: TxPicture, way: 1 | -1, amount: number, state: TxState, via: string | null = null): TxFacts =>
    ({ name, picture, sign: state === 'done' || state === 'pending' ? way : 0, amount, state, via });
  switch (x.transactionType) {
    case 'TransactionType.top_up': return facts('tx_type_top_up', 'top_up', 1, got, stateOf(x.transactionSenderStatus), from?.paymentMethodDetails?.paymentMethodIdentity || null);
    case 'TransactionType.withdraw': {
      const d = to?.userDetails?.paymentDetails;
      return facts('tx_type_withdraw', 'withdraw', -1, sent + fee, stateOf(x.transactionReceiverStatus), d?.bankName ? d.bankName + ends(d.accountNumber) : to?.paymentMethodDetails?.paymentMethodIdentity || null);
    }
    case 'TransactionType.quiz': {
      const s = stateOf(x.transactionReceiverStatus), entry = inQuiz || s === 'failed';
      return facts(entry ? 'tx_type_quiz' : 'tx_type_spent', entry ? 'entry' : 'spent', -1, got, s === 'failed' ? 'returned' : s);
    }
    case 'TransactionType.participation': return facts(inQuiz ? 'tx_type_prize' : 'tx_type_participation', inQuiz ? 'earned' : 'given', 1, got, stateOf(x.transactionReceiverStatus));
    case 'TransactionType.buy_in': return facts('tx_type_buy_in', 'spent', -1, sent, stateOf(x.transactionSenderStatus));
    case 'TransactionType.payment': return facts('tx_type_payment', 'spent', -1, sent, stateOf(x.transactionSenderStatus));
    default: return facts('tx_type_other', 'spent', -1, sent, 'unknown');
  }
}

/** The cash side of a payment that has one. A top up: they pay the amount and its fee in their currency. A withdrawal: they get the amount, and
 *  the fee is in coins. The rate is always how many coins one unit of the currency is. */
export type TxCash = { out: boolean; currency: string; cash: number; fee: number; rate: number; way: string; checker: string; account: PaymentDetails | null };
export function txCash(x: TransactionModel): TxCash | null {
  const out = x.transactionType === 'TransactionType.withdraw';
  if (!out && x.transactionType !== 'TransactionType.top_up' && x.transactionType !== 'TransactionType.buy_in') return null;
  const side = out ? x.paymentProfileReceiverDetails : x.paymentProfileSenderDetails, fee = Math.abs(Number(x.transactionFee) || 0);
  if (!side) return null;
  return {
    out, fee, currency: side.paymentWalletDetails?.paymentWalletCurrency ?? '', rate: Number(x.transactionSenderRate) || 0,
    cash: out ? Math.abs(Number(x.transactionReceiverAmount) || 0) : Math.abs(Number(x.transactionSenderAmount) || 0) + fee,
    way: side.paymentMethodDetails?.paymentMethodIdentity ?? '', checker: side.paymentMethodDetails?.paymentMethodChecker ?? '', account: side.userDetails?.paymentDetails ?? null,
  };
}

const dayOf = (iso: string) => { const d = new Date(iso); return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime(); };

/** Newest first, a heading for each day: Today, Yesterday, then the date. */
export function byDay(list: TransactionModel[], lang: string, now = new Date()): { day: number; name: string; list: TransactionModel[] }[] {
  const out: { day: number; name: string; list: TransactionModel[] }[] = [], today = dayOf(now.toISOString());
  for (const x of list) {
    const day = dayOf(x.transactionCreatedAt), last = out[out.length - 1];
    if (last?.day === day) { last.list.push(x); continue; }
    const ago = Math.round((today - day) / 864e5);
    const name = ago === 0 || ago === 1 ? new Intl.RelativeTimeFormat(lang, { numeric: 'auto' }).format(-ago, 'day')
      : new Date(day).toLocaleDateString(lang, { weekday: 'short', day: 'numeric', month: 'long', ...(new Date(day).getFullYear() === now.getFullYear() ? {} : { year: 'numeric' }) });
    out.push({ day, name: name.charAt(0).toUpperCase() + name.slice(1), list: [x] });
  }
  return out;
}

/** Rows just read put over the ones held: a changed one is replaced, a new one takes its place by time. */
export function putOver(held: TransactionModel[], fresh: TransactionModel[]): TransactionModel[] {
  const all = new Map(held.map((x) => [x.transactionId, x]));
  for (const x of fresh) all.set(x.transactionId, x);
  return [...all.values()].sort((a, b) => (a.sortCreatedId < b.sortCreatedId ? 1 : a.sortCreatedId > b.sortCreatedId ? -1 : 0));
}
