import { describe, expect, it } from 'vitest';
import { ALL_OPEN, readOpen } from './open-rules';

describe('what is open', () => {
  it('reads the server’s answer', () => expect(readOpen({ games: false, add: false, out: true, tell: true, told: true })).toEqual({ games: false, add: false, out: true, tell: true, told: true }));
  it('a visitor has nothing to be told', () => expect(readOpen({ games: true, add: true, out: true })).toEqual(ALL_OPEN));
  it('an answer it does not know changes nothing', () => { for (const x of [null, undefined, {}, { games: 'no' }, { error: 'unavailable' }]) expect(readOpen(x)).toBeNull(); });
});
