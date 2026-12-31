import { existsSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { GAMES, fullScore, gameOf, play, todaysGame, told, worth } from './game-rules';

describe.each(GAMES.map((g) => [g.id, g] as const))('%s', (_id, g) => {
  it('has enough questions for three goes before one comes back, or nearly', () => expect(g.rounds.length).toBeGreaterThanOrEqual(g.count * 2));
  it('every question is whole, in both languages, and fits a phone', () => {
    expect(new Set(g.rounds.map((r) => r.id)).size).toBe(g.rounds.length);
    for (const r of g.rounds) {
      expect(r.options.length, r.id).toBe({ clues: 4, grab: 5, bool: 2, pick: 4 }[g.kind]);
      expect(r.clues?.length ?? 0, r.id).toBe(g.kind === 'clues' ? 3 : 0);
      for (const l of ['en', 'fr'] as const) {
        expect(new Set(r.options.map((o) => o[l])).size, `${r.id}: two answers read the same`).toBe(r.options.length);
        r.options.forEach((o) => expect(o[l].length, o[l]).toBeLessThanOrEqual(26));
        for (const w of [r.ask, r.why, ...(r.clues ?? [])]) if (w) { expect(w[l].trim(), r.id).not.toBe(''); expect(w[l].length, w[l]).toBeLessThanOrEqual(w === r.ask ? 190 : 100); }
      }
    }
  });
  it('its drawings are there', () => { for (const a of [g.at, g.face, g.glad, g.sad]) expect(existsSync(`public/story/${a}.svg`), a).toBe(true); });
  it('a go has no question twice and one right answer each', () => {
    const go = play(g);
    expect(go.length).toBe(g.count); expect(new Set(go.map((t) => t.round.id)).size).toBe(g.count);
    for (const t of go) { expect(t.options.filter((o) => o.right).length).toBe(1); expect(t.options.find((o) => o.right)!.words).toEqual(t.round.options[0]); }
  });
});

it('opens on the question a reel showed, then on ones not seen yet', () => {
  const g = gameOf('who-am-i')!, seen = g.rounds.slice(1, 6).map((r) => r.id), go = play(g, seen, 'sudan').map((t) => t.round.id);
  expect(go[0]).toBe('sudan'); expect(go.slice(1).some((x) => seen.includes(x))).toBe(false);
  expect(play(g, g.rounds.map((r) => r.id)).map((t) => t.round.id)).toEqual(g.rounds.slice(0, g.count).map((r) => r.id));
});
it('True stays before False', () => { for (const t of play(gameOf('true-or-false')!)) expect(t.options.map((o) => o.words.en)).toEqual(['True', 'False']); });
it('fewer clues earn more', () => { const g = gameOf('who-am-i')!; expect([1, 2, 3].map((n) => worth(g, n))).toEqual([3, 2, 1]); expect(fullScore(g)).toBe(15); expect(worth(gameOf('think-twice')!, 1)).toBe(1); });
it('has another game each day', () => expect(todaysGame(0)).not.toBe(todaysGame(864e5)));
it('never says the answer twice', () => {
  const one = (id: string, q: string) => play(gameOf(id)!, [], q)[0];
  const peru = gameOf('odd-one-out')!.rounds.find((r) => r.options[0].en === 'Peru')!;
  expect(told(one('odd-one-out', peru.id), 'en')).toEqual(['Peru', ' is in South America.']);
  expect(told(one('wrong-capital', gameOf('wrong-capital')!.rounds[0].id), 'en')[0]).toBe('Yamoussoukro.');
  for (const g of GAMES) for (const l of ['en', 'fr']) for (const r of g.rounds) { const [a, b] = told(one(g.id, r.id), l); expect((a + b).includes(`${r.options[0][l as 'en']}. ${r.options[0][l as 'en']} `), r.id).toBe(false); }
});
