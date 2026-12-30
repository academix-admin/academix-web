import { describe, it, expect } from 'vitest';
import { keepFrom, slugIn } from './came-from';

describe('which link brought someone', () => {
  it('reads only names we could have made', () => {
    expect(slugIn('?q=1&via=Traps-IG')).toBe('traps-ig');
    for (const bad of ['', '?via=', '?via=a', '?via=-x', '?via=a%20b', `?via=${'x'.repeat(31)}`, '?via=<b>']) expect(slugIn(bad), bad).toBeNull();
  });
  it('the first link wins, for thirty days', () => {
    const first = keepFrom(null, 'one', 1000)!;
    expect(first).toEqual({ slug: 'one', at: 1000, opened: false, told: [] });
    expect(keepFrom(JSON.stringify(first), 'two', 2000)?.slug).toBe('one');
    expect(keepFrom(JSON.stringify(first), 'two', 1000 + 31 * 86_400_000)?.slug).toBe('two');
    expect(keepFrom(JSON.stringify(first), null, 1000 + 31 * 86_400_000)).toBeNull();
  });
  it('nothing kept, or something broken', () => { expect(keepFrom(null, null, 1)).toBeNull(); expect(keepFrom('{oops', 'two', 1)?.slug).toBe('two'); });
});
