import { afterEach, describe, expect, it, vi } from 'vitest';
import { listAsk, publicList } from './public-lists';

const ask = (name: string, q = '') => listAsk(name, new URLSearchParams(q));
const id = '645beb28-4eb2-4cda-857b-d774e8b39517';

describe('lists kept near the visitor', () => {
  it('asks only the lists it knows', () => {
    expect(ask('get_user_balance')).toBeNull();
    expect(ask('constructor')).toBeNull();
    expect(ask('roles', 'l=fr')?.args).toEqual({ p_locale: 'fr' });
    expect(ask('roles', 'l=xx')?.args).toEqual({ p_locale: 'en' });
    expect(ask('help', 'l=fr')).toMatchObject({ fn: 'help_public', args: { p_locale: 'fr' } });
  });
  it('the same words are one question, and a strange one is refused', () => {
    expect(ask('practice-topics', 'find=%20Rivers')).toEqual(ask('practice-topics', 'find=rivers'));
    expect(ask('practice-topics', 'skip=30&l=en')?.args).toEqual({ p_locale: 'en', p_skip: 30, p_limit_by: 30 });
    expect(ask('practice-topics', 'skip=-1')).toBeNull();
    expect(ask('practice-topics', `find=${'a'.repeat(61)}`)).toBeNull();
  });
  it('a wallet or a challenge must be a real id', () => {
    expect(ask('ways-in')).toBeNull();
    expect(ask('ways-out', 'wallet=1 or 1=1')).toBeNull();
    expect(ask('ways-in', `wallet=${id}`)?.args.p_wallet_id).toBe(id);
    expect(ask('payouts')?.args.p_challenge_id).toBeNull();
    expect(ask('payouts', 'challenge=x')).toBeNull();
  });
});

describe('asking from a page', () => {
  afterEach(() => vi.unstubAllGlobals());
  it('one address for one question, blanks left out', async () => {
    const get = vi.fn(async () => new Response('[1]')); vi.stubGlobal('fetch', get);
    expect(await publicList('practice-topics', { skip: 0, l: 'en', find: '' })).toEqual({ data: [1], error: null });
    expect((get.mock.calls as unknown[][])[0][0]).toBe('/api/lists/practice-topics?l=en');
  });
  it('a refusal or a dropped line is an error, never an empty list', async () => {
    vi.stubGlobal('fetch', vi.fn(async () => new Response('{}', { status: 503 })));
    expect((await publicList('roles')).error).toBeTruthy();
    vi.stubGlobal('fetch', vi.fn(async () => { throw new TypeError('offline'); }));
    expect((await publicList('roles')).data).toBeNull();
  });
});
