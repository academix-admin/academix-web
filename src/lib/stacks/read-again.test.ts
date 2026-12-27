import { describe, expect, it } from 'vitest';
import { readAgain, type Lists } from '@/app/(secondary)/main/quiz-stack/creator-topics/mine-others';

const l = (yours: string[], others: string[] = [], moreYours = false, moreOthers = false): Lists<string> => ({ yours, others, moreYours, moreOthers });
const id = (s: string) => s;
describe('a list read again when you come back', () => {
  it('starts from the first page alone', () => expect(readAgain(l(['a'], ['x'], true), null, id)).toEqual(l(['a'], ['x'], true)));
  it('keeps what was scrolled to, once each, and whether there is more', () =>
    expect(readAgain(l(['new', 'a'], ['x'], true, true), l(['a', 'b', 'c'], ['x'], false, true), id)).toEqual(l(['new', 'a', 'b', 'c'], ['x'], false, true)));
  it('a whole short list is the last word: what went is gone', () => expect(readAgain(l(['a']), l(['a', 'b']), id)).toEqual(l(['a'])));
});
