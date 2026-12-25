import { describe, expect, it } from 'vitest';
import { isReadRequest } from './read-request';

const rpc = (n: string) => isReadRequest(`https://x.supabase.co/rest/v1/rpc/${n}`, { method: 'POST' });

describe('which requests may give up', () => {
  it('reads do', () => {
    for (const n of ['get_quiz_result', 'fetch_user_transaction_by_id', 'play_credit_summary', 'integrity_my_hold']) expect(rpc(n)).toBe(true);
    expect(isReadRequest('https://x.supabase.co/rest/v1/users_table?select=*', { method: 'GET' })).toBe(true);
  });
  it('writes and sign-in never do', () => {
    for (const n of ['gift_create', 'treasury_fund', 'ad_account_fund', 'first_game_claim', 'make_payment', 'integrity_decide']) expect(rpc(n)).toBe(false);
    expect(isReadRequest('https://x.supabase.co/rest/v1/users_table', { method: 'PATCH' })).toBe(false);
    expect(isReadRequest('https://x.supabase.co/auth/v1/token', { method: 'POST' })).toBe(false);
  });
});
