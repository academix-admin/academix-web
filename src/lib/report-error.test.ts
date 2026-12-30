import { describe, it, expect } from 'vitest';
import { notSaved, placeOf, refusalOf, worthReporting } from './report-error';

describe('what is reported', () => {
  it('the place says which page, never which person or game', () => {
    expect(placeOf('/quiz/3f2b8c1a-1111-4222-8333-444455556666')).toBe('/quiz/:id');
    expect(placeOf('/q/ab3dkm9z')).toBe('/q/:code');
    expect(placeOf('/play/ab3dkm9z')).toBe('/play/:code');
    expect(placeOf('/consent/AbC123')).toBe('/consent/:token');
  });
  it('a lost connection is not a fault', () => {
    for (const m of ['TypeError: Failed to fetch', 'AbortError: The operation was aborted', 'Script error.', '']) expect(worthReporting(m)).toBe(false);
  });
  it('each failure once, ten at most a visit', () => {
    expect(worthReporting('TypeError: a')).toBe(true);
    expect(worthReporting('TypeError: a')).toBe(false);
    for (let i = 0; i < 20; i++) worthReporting(`E ${i}`);
    expect(worthReporting('TypeError: b')).toBe(false);
  });
});

describe('a refused action', () => {
  const u = 'https://x.supabase.co/rest/v1/rpc/advert_my_save';
  it('a broken save is one line with its reason', () => {
    expect(refusalOf(u, 400, '{"code":"22023","message":"cannot extract elements from a scalar"}')).toBe('Refused 400 rest/v1/rpc/advert_my_save: 22023 cannot extract elements from a scalar');
    expect(refusalOf('https://x.supabase.co/auth/v1/recover?redirect_to=a', 500, '{"code":500,"error_code":"unexpected_failure","msg":"Error sending recovery email"}')).toBe('Refused 500 auth/v1/recover: 500 Error sending recovery email');
    expect(refusalOf('https://a.execute-api.eu-north-1.amazonaws.com/prod/make', 502, 'oops')).toBe('Refused 502 prod/make: oops');
  });
  it('an ordinary answer is not a fault', () => {
    expect(refusalOf(u, 200, '')).toBeNull();
    for (const s of [401, 423]) expect(refusalOf(u, s, '{}')).toBeNull();
    expect(refusalOf(u, 403, '{"code":"AX_GUARDIAN_CONSENT"}')).toBeNull();
    expect(refusalOf('https://x.supabase.co/auth/v1/token', 400, '{"msg":"Invalid login credentials"}')).toBeNull();
    expect(refusalOf(u, 400, '{"code":"P0001","message":"share_not_found"}')).toBeNull();
  });
  it('says what to tell a person whose question did not save', () => {
    expect(notSaved('question', 200, { status: 'ContentSubmission.blocked' })).toBe('blocked');
    expect(notSaved('question', 200, { status: 'ContentSubmission.failed', error: 'Failed to parse AI response' })).toBe('busy');
    expect(notSaved('question', 503, {})).toBe('busy');
    expect(notSaved('question', 400, {})).toBe('failed');
  });
});
