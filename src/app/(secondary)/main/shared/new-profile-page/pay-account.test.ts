import { describe, expect, it } from 'vitest';
import { findBanks, holderKey, places, popular, type Bank } from './pay-account';

const banks: Bank[] = ['Access Bank', 'Abia MFB', 'First Bank of Nigeria', 'First City Monument Bank', 'Guaranty Trust Bank', 'Kuda Bank', 'New Access MFB', 'OPay', 'United Bank for Africa'].map((name, i) => ({ id: i, code: `0${i}`, name }));
describe('a payment account', () => {
  it('offers the banks most people use first, in their own order', () => expect(popular(banks).map((b) => b.name)).toEqual(['OPay', 'Kuda Bank', 'Access Bank', 'Guaranty Trust Bank', 'First Bank of Nigeria', 'United Bank for Africa']));
  it('finds a bank by the start of its name before the middle, and by its short name', () => {
    expect(findBanks(banks, 'access').map((b) => b.name)).toEqual(['Access Bank', 'New Access MFB']);
    expect([findBanks(banks, 'GTB')[0].name, findBanks(banks, 'uba')[0].name, findBanks(banks, 'fcmb')[0].name]).toEqual(['Guaranty Trust Bank', 'United Bank for Africa', 'First City Monument Bank']);
    expect([findBanks(banks, '  '), findBanks(banks, 'zzz'), findBanks(banks, 'a', 2).length]).toEqual([[], [], 2]);
  });
  it('fills the number in its places', () => expect([places(''), places('01234'), places('0123456789')]).toEqual(['•••• ••• •••', '0123 4•• •••', '0123 456 789']));
  it('keeps a found name to the bank and number it was found for', () => {
    expect(holderKey(banks[0], '0123456789')).toBe('00|0123456789');
    expect([holderKey(null, '0123456789'), holderKey(banks[0], '012345678')]).toEqual(['', '']);
  });
});
