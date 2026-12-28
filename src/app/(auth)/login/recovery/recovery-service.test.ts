import { describe, expect, it, vi } from 'vitest';

vi.mock('@/lib/supabase/client', () => ({ supabaseBrowser: {} }));
vi.mock('@/utils/checkers', () => ({ recoveryContact: vi.fn() }));

import { checkRecoveryContact, findRecovery, sendRecoveryCode, setNewPassword, type RecoveryDeps } from './recovery-service';
import type { RecoveryContact } from '@/models/user-data';

const account = (kind: 'email' | 'phone' | 'username', fits = false): RecoveryContact => ({
  type: `UserLoginType.${kind}`, hint: kind === 'phone' ? '+234 ••• 000' : 'a•••@example.com', fits,
});
const login = { loginType: 'UserLoginType.username', loginDetails: '@ada' };
const byEmail = { loginType: 'UserLoginType.email', loginDetails: 'ada@example.com' };

function deps(over: Partial<RecoveryDeps> = {}): RecoveryDeps & { calls: string[] } {
  const calls: string[] = [];
  return {
    calls,
    contact: async () => account('email'),
    sendEmailCode: async (e) => { calls.push(`email:${e}`); return { error: null }; },
    sendPhoneCode: async (p) => { calls.push(`phone:${p}`); return { error: null }; },
    updatePassword: async () => ({ data: { user: { id: 'u1' } }, error: null }),
    ...over,
  };
}

describe('findRecovery', () => {
  it('found by username, only a hint is known', async () => {
    expect(await findRecovery(login, deps())).toEqual({ kind: 'found', methods: [{ type: 'UserLoginType.email', value: '', hint: 'a•••@example.com' }] });
    expect(await findRecovery(login, deps({ contact: async () => account('phone') }))).toMatchObject({ methods: [{ type: 'UserLoginType.phone', value: '', hint: '+234 ••• 000' }] });
  });

  it('found by the email itself, the code goes to what was typed', async () => {
    expect(await findRecovery(byEmail, deps({ contact: async () => account('email', true) }))).toEqual({ kind: 'found', methods: [{ type: 'UserLoginType.email', value: 'ada@example.com' }] });
  });

  it('too many tries', async () => {
    expect(await findRecovery(login, deps({ contact: async () => 'wait' }))).toEqual({ kind: 'wait' });
  });

  it('no account', async () => {
    expect(await findRecovery(login, deps({ contact: async () => null }))).toEqual({ kind: 'notFound' });
  });

  it('an account with no email or phone sign-in cannot be recovered here', async () => {
    expect((await findRecovery(login, deps({ contact: async () => account('username') }))).kind).toBe('failed');
  });

  it('a lookup that throws fails with the error', async () => {
    const boom = new Error('offline');
    expect(await findRecovery(login, deps({ contact: async () => { throw boom; } }))).toEqual({ kind: 'failed', error: boom });
  });
});

describe('checkRecoveryContact', () => {
  it('asks about what was typed, and says yes, no or wait', async () => {
    const asked: (string | undefined)[] = [];
    const d = (r: RecoveryContact | 'wait' | null) => deps({ contact: async (_, typed) => { asked.push(typed); return r; } });
    expect(await checkRecoveryContact(login, 'ada@example.com', d(account('email', true)))).toBe('yes');
    expect(await checkRecoveryContact(login, 'b@example.com', d(account('email')))).toBe('no');
    expect(await checkRecoveryContact(login, 'b@example.com', d('wait'))).toBe('wait');
    expect(asked).toEqual(['ada@example.com', 'b@example.com', 'b@example.com']);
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
