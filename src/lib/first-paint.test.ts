import { describe, expect, it } from 'vitest';
import { drawnOnServer } from './first-paint';

describe('drawnOnServer', () => {
  it('is true for public pages only', () => {
    for (const p of ['/', '/index', '/help', '/privacy', '/play', '/practise', '/practise/3f2a-91', '/try/quiz', '/story', '/story/wrong-group', '/q/ab12', '/play/ab12']) expect(drawnOnServer(p), p).toBe(true);
    for (const p of ['/main', '/login', '/quiz/12', '/consent/abc', '/auth/callback', '/helpful', '/q/ab/cd', '/play/ab/cd', null]) expect(drawnOnServer(p), String(p)).toBe(false);
  });
});
