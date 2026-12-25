import { describe, expect, it, vi } from 'vitest';

vi.mock('@/lib/supabase/client', () => ({ supabaseBrowser: {} }));
vi.mock('@/utils/checkers', () => ({ ensureSession: vi.fn() }));

import { joinGame, leaveGame, readActiveGame, readGame, type BackendGame, type GameDeps } from './game-service';

const request = { topicsId: 'topic-1', challengeId: 'c-1', poolsId: null, locale: 'en' };
const game = (topic = 'topic-1', pool = 'pool-1') => ({ topics_id: topic, pools_details: { pools_id: pool } }) as unknown as BackendGame;

function deps(over: Partial<GameDeps> & { answer?: unknown; active?: BackendGame | null } = {}) {
  const calls: { url?: string; body?: Record<string, unknown>; rpc?: string }[] = [];
  const d: GameDeps = {
    token: async () => 'jwt',
    post: async (url, _jwt, body) => { calls.push({ url, body: body as Record<string, unknown> }); return over.answer; },
    rpc: async (name) => { calls.push({ rpc: name }); return { data: over.active ?? null, error: null }; },
    ...over,
  };
  return { d, calls };
}
const lost = async () => { throw new Error('network'); };

describe('joinGame', () => {
  it('joins and hands back the game', async () => {
    const { d, calls } = deps({ answer: { status: 'PoolStatus.engaged', quiz_pool: game(), transaction_details: null } });
    expect(await joinGame(request, d)).toEqual({ kind: 'joined', game: game(), transaction: null });
    expect(calls[0].body).not.toHaveProperty('userPin');
  });
  it('sends the PIN only when there is one', async () => {
    const { d, calls } = deps({ answer: { status: 'PoolStatus.engaged', quiz_pool: game() } });
    await joinGame({ ...request, pin: '123987' }, d);
    expect(calls[0].body).toMatchObject({ userPin: '123987' });
  });
  it('reads the game when the server says already in it but leaves the game out', async () => {
    const { d } = deps({ answer: { status: 'PoolStatus.this_active', quiz_pool: null }, active: game() });
    expect(await joinGame(request, d)).toMatchObject({ kind: 'joined', game: game() });
  });
  it('a lost answer that went through is a join, not a failure', async () => {
    const { d } = deps({ post: lost, active: game() });
    expect(await joinGame(request, d)).toMatchObject({ kind: 'joined' });
  });
  it('a lost answer with no game means nothing was taken', async () => {
    const { d } = deps({ post: lost, active: null });
    expect(await joinGame(request, d)).toEqual({ kind: 'notSent' });
  });
  it('another topic being active does not read as this join', async () => {
    const { d } = deps({ post: lost, active: game('topic-2') });
    expect(await joinGame(request, d)).toEqual({ kind: 'notSent' });
  });
  it('says so when it cannot tell whether the join went through', async () => {
    const { d } = deps({ post: lost, rpc: lost });
    expect(await joinGame(request, d)).toEqual({ kind: 'unknown' });
  });
  it('checks after a server fault or a gateway answer with no status', async () => {
    expect(await joinGame(request, deps({ answer: { status: 'PoolStatus.error' }, active: game() }).d)).toMatchObject({ kind: 'joined' });
    expect(await joinGame(request, deps({ answer: { message: 'Endpoint request timed out' } }).d)).toEqual({ kind: 'notSent' });
  });
  it('tells the PIN cases apart', async () => {
    const pin = (more: object) => deps({ answer: { status: 'PoolStatus.pinError', ...more } }).d;
    expect(await joinGame(request, deps({ answer: { status: 'PoolStatus.pinRequired' } }).d)).toEqual({ kind: 'pinRequired' });
    expect(await joinGame(request, pin({ not_set: true }))).toEqual({ kind: 'pinNotSet' });
    expect(await joinGame(request, pin({ attempts_left: 2 }))).toEqual({ kind: 'pinWrong', attemptsLeft: 2 });
    expect(await joinGame(request, pin({ attempts_left: 0, locked_until: 'x' }))).toEqual({ kind: 'pinLocked', until: 'x' });
  });
  it('passes a refusal on, and a closed game apart', async () => {
    expect(await joinGame(request, deps({ answer: { status: 'PoolStatus.pool_full' } }).d)).toEqual({ kind: 'refused', status: 'PoolStatus.pool_full' });
    expect(await joinGame(request, deps({ answer: { status: 'PoolStatus.pool_no_longer_available' } }).d)).toEqual({ kind: 'gone' });
  });
  it('sends nothing when signed out', async () => {
    const { d, calls } = deps({ token: async () => null });
    expect(await joinGame(request, d)).toEqual({ kind: 'signedOut' });
    expect(calls).toEqual([]);
  });
});

describe('leaveGame', () => {
  it('leaves, and says when the game has started', async () => {
    expect(await leaveGame('en', deps({ answer: { status: 'PoolActive.success', pools_id: 'p' } }).d)).toEqual({ kind: 'left', poolsId: 'p' });
    expect(await leaveGame('en', deps({ answer: { status: 'PoolActive.blocked' } }).d)).toEqual({ kind: 'started' });
  });
  it('a lost answer is checked: out of the game is left, still in is failed', async () => {
    expect(await leaveGame('en', deps({ post: lost, active: null }).d)).toEqual({ kind: 'left', poolsId: null });
    expect(await leaveGame('en', deps({ post: lost, active: game() }).d)).toEqual({ kind: 'failed' });
    expect(await leaveGame('en', deps({ post: lost, rpc: lost }).d)).toEqual({ kind: 'failed' });
  });
});

describe('reads', () => {
  it('no game and could not ask are different', async () => {
    expect(await readActiveGame('en', deps().d)).toEqual({ ok: true, value: null });
    expect(await readActiveGame('en', deps({ rpc: lost }).d)).toEqual({ ok: false });
    expect(await readActiveGame('en', deps({ rpc: async () => ({ data: null, error: { code: '500' } }) }).d)).toEqual({ ok: false });
  });
  it('reads one game by id, and falls back to the open games until the function is live', async () => {
    expect(await readGame('pool-1', 'en', deps({ active: game() }).d)).toEqual({ ok: true, value: game() });
    const old = deps({ rpc: async (name) => name === 'get_quiz_pool' ? { data: null, error: { code: 'PGRST202' } } : { data: [game('t', 'other'), game()], error: null } });
    expect(await readGame('pool-1', 'en', old.d)).toEqual({ ok: true, value: game() });
    expect(await readGame('nope', 'en', old.d)).toEqual({ ok: true, value: null });
  });
});
