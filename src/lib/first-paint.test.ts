import { describe, expect, it } from 'vitest';
import { drawnOnServer } from './first-paint';

describe('drawnOnServer', () => {
  it('is true for public pages only', () => {
    for (const p of ['/', '/help', '/privacy', '/play', '/practise', '/practise/3f2a-91', '/try/quiz', '/q/ab12']) expect(drawnOnServer(p), p).toBe(true);
    for (const p of ['/main', '/login', '/quiz/12', '/consent/abc', '/auth/callback', '/helpful', '/q/ab/cd', null]) expect(drawnOnServer(p), String(p)).toBe(false);
  });
});
