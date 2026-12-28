import { describe, expect, it, vi } from 'vitest';

// The real dependencies build a Supabase client on import; these tests pass fakes instead.
vi.mock('@/lib/supabase/client', () => ({ supabaseBrowser: {} }));
vi.mock('@/utils/checkers', () => ({ signInContact: vi.fn(), fetchUserData: vi.fn() }));
vi.mock('@/utils/gate', () => ({ signInGateStatus: vi.fn() }));

import { signIn, type LoginDeps } from './login-service';
import type { UserData, SignInContact } from '@/models/user-data';

const emailLogin = { loginType: 'UserLoginType.email', loginDetails: 'ada@example.com' };
const user = { usersId: 'u1' } as unknown as UserData;
const account = (kind: 'email' | 'phone' | 'username'): SignInContact => ({ type: `UserLoginType.${kind}`, contact: kind === 'phone' ? '+2348000000000' : 'ada@example.com' });

function deps(over: Partial<LoginDeps> = {}): LoginDeps & { calls: string[] } {
  const calls: string[] = [];
  return {
    calls,
    contact: async () => account('email'),
    signInWithPassword: async (c) => {
      calls.push('email' in c ? `email:${c.email}` : `phone:${c.phone}`);
      return { data: { user: { id: 'u1' } }, error: null };
    },
    resend: async (r) => {
      calls.push(`resend:${r.type}`);
      return { error: null };
    },
    fetchUserData: async () => user,
    signInGateStatus: async () => null,
    ...over,
  };
}

const failWith = (error: { code?: string; status?: number }) => async () => ({ data: { user: null }, error });

describe('signIn', () => {
  it('too many tries: nothing more is asked', async () => {
    const d = deps({ contact: async () => 'wait' });
    expect(await signIn(emailLogin, 'Ab1!xy', 'en', d)).toEqual({ kind: 'wait' });
    expect(d.calls).toEqual([]);
  });

  it('signs in an email account and loads the user', async () => {
    const d = deps();
    expect(await signIn(emailLogin, 'Ab1!xy', 'en', d)).toEqual({ kind: 'signedIn', user });
    expect(d.calls).toEqual(['email:ada@example.com']);
  });

  it('signs in a phone account by its phone, whatever was typed', async () => {
    const d = deps({ contact: async () => account('phone') });
    expect((await signIn(emailLogin, 'Ab1!xy', 'en', d)).kind).toBe('signedIn');
    expect(d.calls).toEqual(['phone:+2348000000000']);
  });

  it('no account is the same message as a wrong password', async () => {
    expect(await signIn(emailLogin, 'x', 'en', deps({ contact: async () => null }))).toEqual({
      kind: 'invalidCredentials',
    });
    expect(
      await signIn(emailLogin, 'x', 'en', deps({ signInWithPassword: failWith({ code: 'invalid_credentials' }) })),
    ).toEqual({ kind: 'invalidCredentials' });
  });

  it('unconfirmed email: a new code, then the OTP page', async () => {
    const d = deps({ signInWithPassword: failWith({ code: 'email_not_confirmed' }) });
    expect(await signIn(emailLogin, 'x', 'en', d)).toEqual({
      kind: 'needsOtp',
      verificationType: 'UserLoginType.email',
      verificationValue: 'ada@example.com',
    });
    expect(d.calls).toContain('resend:signup');
  });

  it('unconfirmed phone: an SMS code', async () => {
    const d = deps({ contact: async () => account('phone'), signInWithPassword: failWith({ code: 'phone_not_confirmed' }) });
    expect(await signIn(emailLogin, 'x', 'en', d)).toMatchObject({ kind: 'needsOtp', verificationValue: '+2348000000000' });
    expect(d.calls).toContain('resend:sms');
  });

  it('a code that cannot be sent fails instead of opening the OTP page', async () => {
    const d = deps({
      signInWithPassword: failWith({ code: 'email_not_confirmed' }),
      resend: async () => ({ error: new Error('rate limited') }),
    });
    expect((await signIn(emailLogin, 'x', 'en', d)).kind).toBe('failed');
  });

  it('the gate refusing (a flattened 500) is told as region blocked', async () => {
    const d = deps({ signInWithPassword: failWith({ status: 500 }), signInGateStatus: async () => 'blocked' });
    expect(await signIn(emailLogin, 'x', 'en', d)).toEqual({ kind: 'regionBlocked' });
  });

  it('a 500 the gate does not explain is a failure, not silence', async () => {
    const d = deps({ signInWithPassword: failWith({ status: 500 }) });
    expect((await signIn(emailLogin, 'x', 'en', d)).kind).toBe('failed');
  });

  it('a user record that does not load is a failure', async () => {
    expect((await signIn(emailLogin, 'x', 'en', deps({ fetchUserData: async () => null }))).kind).toBe('failed');
  });

  it('a lookup that throws is a failure carrying the error', async () => {
    const boom = new Error('offline');
    const result = await signIn(emailLogin, 'x', 'en', deps({ contact: async () => { throw boom; } }));
    expect(result).toEqual({ kind: 'failed', error: boom });
  });
});
