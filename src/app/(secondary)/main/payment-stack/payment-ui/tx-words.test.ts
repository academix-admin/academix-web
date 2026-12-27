import { describe, expect, it } from 'vitest';
import { TransactionModel } from '@/models/transaction-model';
import { byDay, putOver, txCash, txFacts } from './tx-words';

const tx = (over: Record<string, unknown>) => ({ transactionId: 'a', sortCreatedId: '1', transactionCreatedAt: '2026-12-23T10:00:00', transactionSenderAmount: 100, transactionReceiverAmount: 90,
  transactionSenderStatus: 'TransactionStatus.success', transactionReceiverStatus: 'TransactionStatus.success', poolsId: null, ...over }) as unknown as TransactionModel;

describe('a transaction in words', () => {
  it('money in is never called a fee', () => {
    expect(txFacts(tx({ transactionType: 'TransactionType.participation', poolsId: 'p' }))).toMatchObject({ name: 'tx_type_prize', sign: 1, amount: 90, state: 'done' });
    expect(txFacts(tx({ transactionType: 'TransactionType.participation' }))).toMatchObject({ name: 'tx_type_participation', picture: 'given', sign: 1 });
  });
  it('an entry given back is returned, with no sign', () => {
    expect(txFacts(tx({ transactionType: 'TransactionType.quiz', poolsId: 'p', transactionReceiverStatus: 'TransactionStatus.failed' }))).toMatchObject({ name: 'tx_type_quiz', state: 'returned', sign: 0 });
    expect(txFacts(tx({ transactionType: 'TransactionType.quiz' }))).toMatchObject({ name: 'tx_type_spent', sign: -1 });
  });
  it('a withdrawal says where it went, by the last four', () => {
    const paymentProfileReceiverDetails = { userDetails: { paymentDetails: { bankName: 'Wema Bank', accountNumber: '0123450273' } }, paymentMethodDetails: { paymentMethodIdentity: 'Bank account' } };
    expect(txFacts(tx({ transactionType: 'TransactionType.withdraw', transactionReceiverStatus: 'TransactionStatus.pending', paymentProfileReceiverDetails }))).toMatchObject({ via: 'Wema Bank\u00a0••••\u00a00273', state: 'pending', sign: -1, amount: 100 });
  });
  it('the cash side, with the fee where it is charged', () => {
    const paymentProfileSenderDetails = { userDetails: {}, paymentMethodDetails: { paymentMethodIdentity: 'Bank transfer' }, paymentWalletDetails: { paymentWalletCurrency: 'NGN' } }, account = { bankName: 'Wema Bank', accountNumber: '0123450273' };
    const topUp = tx({ transactionType: 'TransactionType.top_up', transactionSenderAmount: 1000, transactionReceiverAmount: 720, transactionFee: 14, transactionSenderRate: 0.72, paymentProfileSenderDetails });
    expect(txCash(topUp)).toMatchObject({ out: false, currency: 'NGN', cash: 1014, fee: 14, rate: 0.72, way: 'Bank transfer', account: null });
    const out = tx({ transactionType: 'TransactionType.withdraw', transactionSenderAmount: -720, transactionReceiverAmount: 1000, transactionFee: 10.08, transactionSenderRate: 0.72, paymentProfileReceiverDetails: { ...paymentProfileSenderDetails, userDetails: { paymentDetails: account } } });
    expect(txCash(out)).toMatchObject({ out: true, currency: 'NGN', cash: 1000, fee: 10.08, rate: 0.72, account });
    expect(txFacts(out).amount).toBeCloseTo(730.08);
    expect(txCash(tx({ transactionType: 'TransactionType.quiz' }))).toBeNull();
  });
  it('a row back from storage keeps its account when its state changes', () => {
    const row = new TransactionModel({ transaction_type: 'TransactionType.withdraw', payment_profile_receiver_details: { users_details: { users_id: 'u', users_names: 'Ada', payment_details: { bank_name: 'Wema Bank', account_number: '0123450273' } }, payment_method_details: null, payment_wallet_details: null } } as never);
    const held = JSON.parse(JSON.stringify(row));
    expect(txFacts(TransactionModel.from(held).copyWith({ transactionReceiverStatus: 'TransactionStatus.success' })).via).toContain('Wema Bank');
  });
  it('days have names, in the reader’s language', () => {
    const now = new Date('2026-12-24T09:00:00'), list = [tx({ transactionCreatedAt: '2026-12-24T08:00:00' }), tx({ transactionCreatedAt: '2026-12-23T23:00:00' }), tx({}), tx({ transactionCreatedAt: '2025-12-20T10:00:00' })];
    expect(byDay(list, 'en', now).map((d) => [d.name, d.list.length])).toEqual([['Today', 1], ['Yesterday', 2], [expect.stringContaining('2025'), 1]]);
    expect(byDay(list, 'fr', now)[0].name).toBe('Aujourd’hui');
  });
  it('rows just read go over the held ones, newest first', () => {
    const held = [tx({ transactionId: 'b', sortCreatedId: '2' }), tx({ transactionId: 'a', sortCreatedId: '1' })];
    const now = putOver(held, [tx({ transactionId: 'c', sortCreatedId: '3' }), tx({ transactionId: 'b', sortCreatedId: '2', transactionReceiverAmount: 5 })]);
    expect(now.map((x) => x.transactionId)).toEqual(['c', 'b', 'a']);
    expect(now[1].transactionReceiverAmount).toBe(5);
  });
});
