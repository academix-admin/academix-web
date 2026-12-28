import { describe, expect, it, vi } from 'vitest';

vi.mock('@/lib/supabase/client', () => ({ supabaseBrowser: {} }));
vi.mock('@/utils/gate', () => ({ signInGateStatus: vi.fn() }));

import { countdown, resendCode, sendRefusal, verifyCode, verifyType, type OtpDeps } from './otp-service';

function deps(over: Partial<OtpDeps> = {}): OtpDeps & { asked: unknown[] } {
  const asked: unknown[] = [];
  return {
    asked,
    verifyOtp: async (p) => { asked.push(['verify', p]); return { data: { user: { id: 'u1' } }, error: null }; },
    resend: async (p) => { asked.push(['resend', p]); return { error: null }; },
    recoveryByEmail: async (e) => { asked.push(['recoveryEmail', e]); return { error: null }; },
    recoveryByPhone: async (p) => { asked.push(['recoveryPhone', p]); return { error: null }; },
    gateStatus: async () => null,
    ...over,
  };
}

describe('sendRefusal', () => {
  it('asked too soon, a phone that cannot be texted, anything else', () => {
    expect(sendRefusal({ status: 429, code: 'over_email_send_rate_limit' })).toBe('soon');
    expect(sendRefusal({ code: 'over_sms_send_rate_limit' })).toBe('soon');
    expect(sendRefusal({ status: 400, code: 'phone_provider_disabled' })).toBe('phone');
    expect(sendRefusal({ status: 500 })).toBe('failed');
    expect(sendRefusal(new TypeError('fetch failed'))).toBe('failed');
    expect(sendRefusal(undefined)).toBe('failed');
  });
});

describe('verifyType', () => {
  it('email sign-up, email recovery, and text for both', () => {
    expect(verifyType('SignUp', 'UserLoginType.email')).toBe('email');
    expect(verifyType('Recovery', 'UserLoginType.email')).toBe('recovery');
    expect(verifyType('SignUp', 'UserLoginType.phone')).toBe('sms');
    expect(verifyType('Recovery', 'UserLoginType.phone')).toBe('sms');
  });
});

describe('verifyCode', () => {
  it('verified, with the user id, asking with the right address and type', async () => {
    const d = deps();
    expect(await verifyCode('SignUp', 'UserLoginType.email', 'ada@example.com', '123456', 'en', d)).toEqual({ kind: 'verified', userId: 'u1' });
    expect(d.asked).toEqual([['verify', { email: 'ada@example.com', token: '123456', type: 'email' }]]);
    await verifyCode('SignUp', 'UserLoginType.phone', '+2348012345678', '123456', 'en', d);
    expect(d.asked[1]).toEqual(['verify', { phone: '+2348012345678', token: '123456', type: 'sms' }]);
  });

  it('a wrong code; a gate refusal (a 500 the gate explains); a thrown error', async () => {
    const wrong = deps({ verifyOtp: async () => ({ error: { status: 403, code: 'otp_expired' } }) });
    expect(await verifyCode('SignUp', 'UserLoginType.email', 'a@b.co', '1', 'en', wrong)).toEqual({ kind: 'wrong' });
    const blocked = deps({ verifyOtp: async () => ({ error: { status: 500 } }), gateStatus: async () => 'GateStatus.region' });
    expect(await verifyCode('SignUp', 'UserLoginType.email', 'a@b.co', '1', 'en', blocked)).toEqual({ kind: 'regionBlocked' });
    const plain500 = deps({ verifyOtp: async () => ({ error: { status: 500 } }) });
    expect(await verifyCode('SignUp', 'UserLoginType.email', 'a@b.co', '1', 'en', plain500)).toEqual({ kind: 'wrong' });
    const thrown = deps({ verifyOtp: async () => { throw new Error('offline'); } });
    expect((await verifyCode('SignUp', 'UserLoginType.email', 'a@b.co', '1', 'en', thrown)).kind).toBe('failed');
  });
});

describe('resendCode', () => {
  it('sign-up resends; recovery asks for a new recovery code', async () => {
    const d = deps();
    await resendCode('SignUp', 'UserLoginType.email', 'a@b.co', d);
    await resendCode('SignUp', 'UserLoginType.phone', '+234801', d);
    await resendCode('Recovery', 'UserLoginType.email', 'a@b.co', d);
    await resendCode('Recovery', 'UserLoginType.phone', '+234801', d);
    expect(d.asked).toEqual([
      ['resend', { email: 'a@b.co', type: 'signup' }],
      ['resend', { phone: '+234801', type: 'sms' }],
      ['recoveryEmail', 'a@b.co'],
      ['recoveryPhone', '+234801'],
    ]);
  });

  it('fails on an error or a throw', async () => {
    expect((await resendCode('SignUp', 'UserLoginType.email', 'a', deps({ resend: async () => ({ error: { status: 429 } }) }))).kind).toBe('failed');
    expect((await resendCode('Recovery', 'UserLoginType.email', 'a', deps({ recoveryByEmail: async () => { throw new Error('x'); } }))).kind).toBe('failed');
  });
});

describe('countdown', () => {
  it('minutes and padded seconds', () => {
    expect(countdown(300)).toBe('5:00');
    expect(countdown(65)).toBe('1:05');
    expect(countdown(9)).toBe('0:09');
    expect(countdown(-3)).toBe('0:00');
  });
});
