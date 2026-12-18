import { describe, expect, it, vi } from 'vitest';

vi.mock('@/lib/supabase/client', () => ({ supabaseBrowser: {} }));
vi.mock('@/utils/checkers', () => ({ fetchUserDetails: vi.fn() }));

import { findRecovery, sendRecoveryCode, setNewPassword, type RecoveryDeps } from './recovery-service';
import type { UserLoginAccount } from '@/models/user-data';

const account = (type: 'email' | 'phone' | 'username'): UserLoginAccount => ({
  users_email: 'ada@example.com',
  users_phone: '+2348000000000',
  users_names: 'Ada Obi',
  users_login_type: `UserLoginType.${type}`,
});
const login = { loginType: 'UserLoginType.username', loginDetails: '@ada' };
const byEmail = { loginType: 'UserLoginType.email', loginDetails: 'ada@example.com' };

function deps(over: Partial<RecoveryDeps> = {}): RecoveryDeps & { calls: string[] } {
  const calls: string[] = [];
  return {
    calls,
    lookupAccount: async () => account('email'),
    sendEmailCode: async (e) => { calls.push(`email:${e}`); return { error: null }; },
    sendPhoneCode: async (p) => { calls.push(`phone:${p}`); return { error: null }; },
    updatePassword: async () => ({ data: { user: { id: 'u1' } }, error: null }),
    ...over,
  };
}

describe('findRecovery', () => {
  it('an email account offers its email', async () => {
    expect(await findRecovery(login, deps())).toEqual({
      kind: 'found',
      names: 'Ada Obi',
      methods: [{ type: 'UserLoginType.email', value: 'ada@example.com' }],
    });
  });

  it('a phone account offers its phone', async () => {
    const r = await findRecovery(login, deps({ lookupAccount: async () => account('phone') }));
    expect(r).toMatchObject({ kind: 'found', methods: [{ type: 'UserLoginType.phone', value: '+2348000000000' }] });
  });

  it('an email typed for a phone account is not found (as on the app)', async () => {
    const r = await findRecovery(byEmail, deps({ lookupAccount: async () => account('phone') }));
    expect(r).toEqual({ kind: 'notFound' });
  });

  it('an email typed for an email account is found', async () => {
    expect((await findRecovery(byEmail, deps())).kind).toBe('found');
  });

  it('no account', async () => {
    expect(await findRecovery(login, deps({ lookupAccount: async () => null }))).toEqual({ kind: 'notFound' });
  });

  it('an account with no email or phone sign-in cannot be recovered here', async () => {
    expect((await findRecovery(login, deps({ lookupAccount: async () => account('username') }))).kind).toBe('failed');
  });

  it('a lookup that throws fails with the error', async () => {
    const boom = new Error('offline');
    expect(await findRecovery(login, deps({ lookupAccount: async () => { throw boom; } }))).toEqual({ kind: 'failed', error: boom });
  });
});

describe('sendRecoveryCode', () => {
  it('emails or texts the code to the chosen place', async () => {
    const d = deps();
    expect(await sendRecoveryCode({ type: 'UserLoginType.email', value: 'ada@example.com' }, d)).toEqual({ kind: 'sent' });
    expect(await sendRecoveryCode({ type: 'UserLoginType.phone', value: '+234' }, d)).toEqual({ kind: 'sent' });
    expect(d.calls).toEqual(['email:ada@example.com', 'phone:+234']);
  });

  it('a send the server refuses fails', async () => {
    const d = deps({ sendEmailCode: async () => ({ error: { code: 'over_email_send_rate_limit' } }) });
    expect((await sendRecoveryCode({ type: 'UserLoginType.email', value: 'a@b.co' }, d)).kind).toBe('failed');
  });

  it('an unknown kind of method is never sent', async () => {
    const d = deps();
    expect((await sendRecoveryCode({ type: 'UserLoginType.username', value: '@ada' }, d)).kind).toBe('failed');
    expect(d.calls).toEqual([]);
  });
});

describe('setNewPassword', () => {
  it('done', async () => {
    expect(await setNewPassword('Abcdef1!', deps())).toEqual({ kind: 'done' });
  });

  it('the same password as before is told apart', async () => {
    const d = deps({ updatePassword: async () => ({ data: { user: null }, error: { code: 'same_password' } }) });
    expect(await setNewPassword('Abcdef1!', d)).toEqual({ kind: 'samePassword' });
  });

  it('any other refusal, or no user back, fails', async () => {
    const refused = deps({ updatePassword: async () => ({ data: { user: null }, error: { code: 'weak_password' } }) });
    expect((await setNewPassword('x', refused)).kind).toBe('failed');
    const empty = deps({ updatePassword: async () => ({ data: { user: null }, error: null }) });
    expect((await setNewPassword('x', empty)).kind).toBe('failed');
  });
});
