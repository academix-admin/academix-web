import { describe, expect, it } from 'vitest';
import { findPages, nextAfter, pageSize, PAGE } from './find-pages';

type One = { id: string; sortCreatedId: string; sortUpdatedId: string };
const some = (n: number, tag: string): One[] => Array.from({ length: n }, (_, i) => ({ id: tag + i, sortCreatedId: `c${tag}${i}`, sortUpdatedId: `u${tag}${i}` }));
const id = (x: One) => x.id;

describe('pages of the creator lists', () => {
  it('goes on after the last row of a full page, by when it was made for yours and when it changed for others', () => {
    expect(nextAfter('private', some(PAGE, 'a'))).toBe(`ca${PAGE - 1}`);
    expect(nextAfter('creator', some(PAGE, 'a'))).toBe(`ua${PAGE - 1}`);
    expect(nextAfter('private', some(PAGE - 1, 'a'))).toBeNull();
  });
  it('reads the short parts whole: they have no second page', () => {
    expect([pageSize('recent'), pageSize('favourite'), pageSize('private')]).toEqual([100, 100, PAGE]);
    expect(nextAfter('recent', some(PAGE, 'a'))).toBeNull();
  });
  it('asks again only the parts with more, and shows nothing twice', async () => {
    const asked: string[] = [];
    const find = findPages<One>(['recent', 'private', 'creator'], async (kind, after, words) => {
      asked.push(`${kind}:${after ?? ''}:${words}`);
      const rows = kind === 'recent' ? some(2, 'a') : kind === 'private' ? (after ? some(1, 'z') : some(PAGE, 'a')) : some(1, 'o');
      return { rows, next: nextAfter(kind, rows) };
    }, id);
    const first = await find(undefined, '  riv ');
    expect(first.data.length).toBe(PAGE + 1);
    expect(first.cursor).toEqual({ private: `ca${PAGE - 1}` });
    const second = await find(first.cursor, 'riv');
    expect([second.data.map(id), second.cursor]).toEqual([['z0'], undefined]);
    expect(asked).toEqual(['recent::riv', 'private::riv', 'creator::riv', `private:ca${PAGE - 1}:riv`]);
  });
  it('nothing typed asks nothing, and a part that fails is a failure, not "none found"', async () => {
    const dead = findPages<One>(['private', 'creator'], async (kind) => (kind === 'private' ? { rows: [], next: null } : null), id);
    expect(await dead(undefined, '  ')).toEqual({ data: [] });
    await expect(dead(undefined, 'x')).rejects.toThrow();
  });
});
