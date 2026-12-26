import { describe, expect, it } from 'vitest';
import { settle } from './settle';

const later = <T,>(v: T) => new Promise<T>((r) => setTimeout(() => r(v), 5));

describe('settle', () => {
  it('shows it before the server answers', async () => {
    const seen: boolean[] = [];
    const done = settle('a', false, true, (v) => seen.push(v), (on) => later(on));
    expect(seen).toEqual([true]);
    expect(await done).toBe(true);
    expect(seen).toEqual([true]);
  });
  it('quick taps: one request at a time, and the last choice wins', async () => {
    let on = false, out = 0, most = 0, asked = 0, server = false;
    const send = async (want: boolean) => { asked++; most = Math.max(most, ++out); await later(0); out--; server = want; return want; };
    const all = [true, false, true, false, true].map((want) => settle('b', false, want, (v) => { on = v; }, send));
    await Promise.all(all);
    expect([on, server, most, asked]).toEqual([true, true, 1, 1]);
  });
  it('on and off again while the first is out: the second is sent', async () => {
    let server = false; const sent: boolean[] = [];
    const send = async (want: boolean) => { sent.push(want); await later(0); server = want; return want; };
    const first = settle('c', false, true, () => {}, send);
    await settle('c', true, false, () => {}, send);
    await first;
    expect([server, sent]).toEqual([false, [true, false]]);
  });
  it('not saved: put back, and said once', async () => {
    let on = false;
    expect(await settle('d', false, true, (v) => { on = v; }, () => later(null))).toBe(false);
    expect(on).toBe(false);
    expect(await settle('d', false, true, (v) => { on = v; }, () => Promise.reject(new Error('down')))).toBe(false);
  });
  it('a server toggle that was out of step ends on what the person chose', async () => {
    let server = true, on = false;   // followed on another device; this one thinks not
    await settle('e', false, true, (v) => { on = v; }, async () => { server = !server; return server; });
    expect([server, on]).toEqual([true, true]);
  });
});
