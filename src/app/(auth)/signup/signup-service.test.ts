import { describe, expect, it, vi } from 'vitest';

vi.mock('@/lib/supabase/client', () => ({ supabaseBrowser: {} }));
vi.mock('@/utils/checkers', () => ({ ensureSession: vi.fn(), fetchUserData: vi.fn() }));

import { createOAuthAccount, sendSignupCode, type AccountDeps } from './signup-service';
import type { ProfilePayload } from './signup-rules';
import { checkEmail, checkPhone, checkUsername, fetchCountries, fetchLanguages, fetchRoles, findReferral, type SignupDeps } from './signup-service';

type Answer = { data: unknown; error: unknown } | Error;
const reply = async (answer: Answer) => {
  if (answer instanceof Error) throw answer;
  return answer;
};

function deps(over: { email?: Answer; countries?: Answer; languages?: Answer; username?: Answer; phone?: Answer; roles?: Answer; referral?: Answer } = {}): SignupDeps & { asked: string[] } {
  const asked: string[] = [];
  return {
    asked,
    emailExists: (email) => {
      asked.push(`email:${email}`);
      return reply(over.email ?? { data: false, error: null });
    },
    countries: (locale) => {
      asked.push(`countries:${locale}`);
      return reply(over.countries ?? { data: [], error: null });
    },
    languages: (locale) => {
      asked.push(`languages:${locale}`);
      return reply(over.languages ?? { data: [], error: null });
    },
    roles: (locale) => {
      asked.push(`roles:${locale}`);
      return reply(over.roles ?? { data: [], error: null });
    },
    usernameExists: (username) => {
      asked.push(`username:${username}`);
      return reply(over.username ?? { data: false, error: null });
    },
    referral: (username) => {
      asked.push(`referral:${username}`);
      return reply(over.referral ?? { data: null, error: null });
    },
    phoneExists: (phone) => {
      asked.push(`phone:${phone}`);
      return reply(over.phone ?? { data: false, error: null });
    },
  };
}

describe('checkEmail (step 1)', () => {
  it('free, trimmed before asking', async () => {
    const d = deps();
    expect(await checkEmail('  ada@example.com ', d)).toEqual({ kind: 'free' });
    expect(d.asked).toEqual(['email:ada@example.com']);
  });

  it('taken', async () => {
    expect(await checkEmail('ada@example.com', deps({ email: { data: true, error: null } }))).toEqual({ kind: 'taken' });
  });

  it('a server error or a thrown error fails, instead of silently stopping', async () => {
    expect((await checkEmail('a@b.co', deps({ email: { data: null, error: { message: 'gate' } } }))).kind).toBe('failed');
    expect((await checkEmail('a@b.co', deps({ email: new Error('offline') }))).kind).toBe('failed');
  });
});

describe('country and language lists (step 2)', () => {
  const nigeria = { country_id: 'ng', country_identity: 'Nigeria', country_image: null, country_phone_code: '+234', country_phone_digit: 10, country_two_iso_code: 'NG' };

  it('asks in the page language and returns the items', async () => {
    const d = deps({ countries: { data: [nigeria], error: null } });
    expect(await fetchCountries('fr', d)).toEqual({ kind: 'data', items: [nigeria] });
    expect(d.asked).toEqual(['countries:fr']);
  });

  it('an empty list is told apart from a failure', async () => {
    expect(await fetchLanguages('en', deps())).toEqual({ kind: 'empty' });
    expect((await fetchLanguages('en', deps({ languages: { data: null, error: { message: 'x' } } }))).kind).toBe('failed');
    expect((await fetchCountries('en', deps({ countries: new Error('offline') }))).kind).toBe('failed');
  });
});

describe('username and phone (step 3)', () => {
  it('asks with the @ and the full number', async () => {
    const d = deps();
    expect(await checkUsername('ada_obi', d)).toEqual({ kind: 'free' });
    expect(await checkPhone('+2348012345678', d)).toEqual({ kind: 'free' });
    expect(d.asked).toEqual(['username:@ada_obi', 'phone:+2348012345678']);
  });

  it('taken, and a failure is told apart from free', async () => {
    expect(await checkUsername('ada', deps({ username: { data: true, error: null } }))).toEqual({ kind: 'taken' });
    expect((await checkPhone('+234', deps({ phone: { data: null, error: { message: 'timeout' } } }))).kind).toBe('failed');
    expect((await checkUsername('ada', deps({ username: new Error('offline') }))).kind).toBe('failed');
  });
});

describe('roles (step 5)', () => {
  it('asks in the page language; empty and failed are told apart', async () => {
    const student = { roles_id: 's', roles_identity: 'STUDENT' };
    const d = deps({ roles: { data: [student], error: null } });
    expect(await fetchRoles('fr', d)).toEqual({ kind: 'data', items: [student] });
    expect(d.asked).toEqual(['roles:fr']);
    expect(await fetchRoles('en', deps())).toEqual({ kind: 'empty' });
    expect((await fetchRoles('en', deps({ roles: new Error('offline') }))).kind).toBe('failed');
  });
});

describe('referral (step 6)', () => {
  const ada = { users_id: 'u1', users_names: 'Obi Ada', users_username: '@ada' };
  it('asks with the @ and returns the friend', async () => {
    const d = deps({ referral: { data: ada, error: null } });
    expect(await findReferral('ada', d)).toEqual({ kind: 'found', referral: ada });
    expect(d.asked).toEqual(['referral:@ada']);
  });
  it('no one, or a failure, told apart', async () => {
    expect(await findReferral('nobody', deps())).toEqual({ kind: 'notFound' });
    expect((await findReferral('x', deps({ referral: new Error('offline') }))).kind).toBe('failed');
  });
});

describe('createOAuthAccount (step 7, Google)', () => {
  const payload = { users_pin: '048291' } as ProfilePayload;
  const user = { usersId: 'u1' } as never;
  const account = (over: Partial<AccountDeps> = {}): AccountDeps => ({
    sessionToken: async () => 'jwt',
    createOAuthProfile: async () => ({ ok: true, body: { success: true } }),
    loadUser: async () => user,
    createAccount: async () => ({ ok: true, body: { success: true } }),
    ...over,
  });

  it('creates the profile with the session token, then loads the user', async () => {
    const sent: string[] = [];
    const result = await createOAuthAccount(payload, 'u1', 'en', account({
      createOAuthProfile: async (p, token) => { sent.push(`${p.users_pin}:${token}`); return { ok: true, body: {} }; },
    }));
    expect(result).toEqual({ kind: 'created', user });
    expect(sent).toEqual(['048291:jwt']);
  });

  it('a profile made on an earlier try counts as created', async () => {
    const result = await createOAuthAccount(payload, 'u1', 'en', account({
      createOAuthProfile: async () => ({ ok: false, body: { success: false, code: 'PROFILE_EXISTS' } }),
    }));
    expect(result.kind).toBe('created');
  });

  it('fails with the server message, with no session, or when the user cannot be loaded', async () => {
    expect(await createOAuthAccount(payload, 'u1', 'en', account({
      createOAuthProfile: async () => ({ ok: false, body: { success: false, message: 'Username taken' } }),
    }))).toEqual({ kind: 'failed', message: 'Username taken' });
    expect((await createOAuthAccount(payload, 'u1', 'en', account({ sessionToken: async () => null }))).kind).toBe('failed');
    expect((await createOAuthAccount(payload, 'u1', 'en', account({ loadUser: async () => null }))).kind).toBe('failed');
    expect((await createOAuthAccount(payload, 'u1', 'en', account({ sessionToken: async () => { throw new Error('offline'); } }))).kind).toBe('failed');
  });
});

describe('sendSignupCode (verification)', () => {
  const account = (createAccount: AccountDeps['createAccount']): AccountDeps => ({
    sessionToken: async () => null,
    createOAuthProfile: async () => ({ ok: false, body: {} }),
    loadUser: async () => null,
    createAccount,
  });
  const data = { users_email: 'ada@example.com' } as never;

  it('sent, with or without the new record (D14: an existing address answers the same)', async () => {
    expect(await sendSignupCode(data, account(async () => ({ ok: true, body: { success: true, message: 'sent' } })))).toEqual({ kind: 'sent' });
    expect(await sendSignupCode(data, account(async () => ({ ok: true, body: { success: true, user: { users_id: 'u' } } })))).toEqual({ kind: 'sent' });
  });

  it('a refusal or a thrown error fails', async () => {
    expect(await sendSignupCode(data, account(async () => ({ ok: false, body: { success: false, message: 'Missing required fields' } }))))
      .toEqual({ kind: 'failed', message: 'Missing required fields' });
    expect((await sendSignupCode(data, account(async () => { throw new Error('offline'); }))).kind).toBe('failed');
  });
});
