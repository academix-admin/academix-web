import { existsSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { NAMES, STORIES, endingOf, endingsOf, lastChoice, nextArt, rarity } from './story-rules';

describe.each(STORIES.map((s) => [s.id, s] as const))('%s', (_id, s) => {
  it('every scene is reached, every choice leads somewhere, and nothing goes round for ever', () => {
    const seen = new Set<string>();
    const walk = (k: string, path: string[]) => {
      expect(s.scenes[k], `${path.join(' > ')} > ${k}`).toBeDefined();
      expect(path, `a loop at ${k}`).not.toContain(k);
      seen.add(k);
      s.scenes[k].picks?.forEach((p) => walk(p.to, [...path, k]));
    };
    walk(s.start, []);
    expect([...seen].sort()).toEqual(Object.keys(s.scenes).sort());
  });
  it('a scene either asks or ends, and fits a phone', () => {
    for (const [k, n] of Object.entries(s.scenes)) {
      expect(Boolean(n.end) !== Boolean(n.picks?.length), k).toBe(true);
      expect(n.picks?.length ?? 1, k).toBeLessThanOrEqual(3);
      for (const l of ['en', 'fr'] as const) {
        expect(n.say[l].length, `${k} ${l}`).toBeLessThanOrEqual(110);
        n.picks?.forEach((p) => expect(p[l].length, `${k} ${p[l]}`).toBeLessThanOrEqual(60));
      }
      if (n.by) { expect(NAMES[n.by], k).toBeDefined(); expect(n.who.some((w) => w.startsWith(n.by!)), `${n.by} speaks but is not there: ${k}`).toBe(true); }
      for (const a of [n.at, ...n.who]) expect(existsSync(`public/story/${a}.svg`), a).toBe(true);
    }
  });
  it('has endings worth coming back for', () => expect(endingsOf(s).length).toBeGreaterThanOrEqual(6));
});

it('goes back to the last thing they decided', () => {
  const s = STORIES[0];
  expect(lastChoice(s, ['start', 'oops', 'stolen', 'thief'])).toEqual(['start', 'oops', 'stolen']);
  expect(lastChoice(s, ['start', 'oops'])).toBeNull();
});
it('knows an ending from anything else, and what the next tap needs', () => {
  expect(endingOf(STORIES[0], 'thief')?.en).toBe('The politest thief');
  expect(endingOf(STORIES[0], 'oops')).toBeNull();
  expect(endingOf(STORIES[0], 'toString')).toBeNull();
  expect(nextArt(STORIES[0], 'start')).toContain('/story/uncle-hold-angry-phone.svg');
  expect(rarity(3, 10)).toBeNull();
  expect(rarity(7, 100)).toBe(7);
});
