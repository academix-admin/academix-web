import { existsSync, readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { BEAT_WAYS, FAMILIES, SUBJECT_KEYS, WAYS, beatCode, isCode, lookCode, partOf, questionLook, quizBeat, quizLook, readBeat, readLook, suggest, suggestBeats, topicLook } from './looks';
import cases from './looks.cases.json';

const lion = ['Lion', 'Elephant', 'Zebra', 'Giraffe'];
describe('a quiz\'s picture', () => {
  it('has a small, safe drawing for every part', () => {
    for (const k of [...SUBJECT_KEYS, ...Array.from({ length: 8 }, (_, i) => `back${i}`)]) {
      const f = `public/scenes/${k}.svg`;
      expect(existsSync(f), k).toBe(true);
      const svg = readFileSync(f, 'utf8');
      expect(svg.length, k).toBeLessThan(9500);
      expect(svg, k).not.toMatch(/<script|<image|href=|on\w+=|NaN|undefined/);
    }
  });
  it('is what the words say', () => {
    const of = (title: string, scene = 'world') => partOf(quizLook({ id: 'q1', scene, title }));
    expect(of('Who won the World Cup trophy in 1998?', 'football')).toBe('trophy');
    expect(of('Who was the first president of Nigeria?', 'nigeria')).toBe('eagle');
    expect(of('Quelle est la capitale du Sénégal ?')).toBe('pin');
    expect(of('How does a rocket reach space?', 'science')).toBe('rocket');
  });
  it('never shows an answer', () => {
    for (let i = 0; i < 300; i++) {
      const code = quizLook({ id: `n${i}`, scene: 'nature', title: 'Which animal is called the king of the jungle?' }, lion);
      expect(partOf(code)).not.toBe('nature');
      expect(suggest({ family: 'nature', text: 'king of the jungle', answers: lion, turn: i }).map(partOf)).not.toContain('nature');
    }
  });
  it('stays as its maker chose, and an old quiz always gets the same one', () => {
    expect(quizLook({ id: 'x', scene: 'drum-0k', title: 'World Cup trophy' })).toBe('drum-0k');
    const old = { id: '5b0c1f3e-0000-4000-8000-000000000001', scene: 'music', title: 'Guess it' };
    expect(quizLook(old)).toBe(quizLook({ ...old }));
  });
  it('spreads quizzes with nothing to go on over many pictures', () => {
    const got = new Set(Array.from({ length: 400 }, (_, i) => quizLook({ id: `id-${i}`, scene: 'football', title: 'Test' })));
    expect(got.size).toBeGreaterThan(190);
  });
  it('gives two topics of one family their own', () => expect(topicLook('Biology')).not.toBe(topicLook('Chemistry')));
  it('keeps a live game on its topic\'s subject, and changes what is behind it', () => {
    const got = Array.from({ length: 10 }, (_, i) => questionLook('Biology', `q${i}`, null));
    expect(new Set(got.map(partOf))).toEqual(new Set([partOf(topicLook('Biology'))]));
    expect(new Set(got).size).toBeGreaterThan(6);
    expect(new Set(Array.from({ length: 10 }, (_, i) => partOf(questionLook('Biology', `q${i}`, ['Red', 'Blue'])))).size).toBeGreaterThan(2);
  });
  it('reads every code, and shrugs at anything else', () => {
    for (const k of SUBJECT_KEYS) for (let w = 0; w < WAYS; w++) { const c = lookCode(k, w); expect(isCode(c)).toBe(true); expect(readLook(c).part).toBe(k); }
    expect(readLook('no-such').part).toBe('world');
    expect(readLook('').part).toBe('world');
    expect(readLook('calculator-1v').mirror).toBe(false);
  });
});
describe('what a maker is offered', () => {
  it('starts with what the question says, and leaves what they used lately for last', () => {
    const ask = { family: 'science', text: 'What pumps blood round the body?' };
    expect(partOf(suggest(ask)[0])).toBe('heart');
    const again = suggest({ ...ask, used: ['heart-03'] });
    expect(partOf(again[0])).not.toBe('heart');
    expect(again).not.toContain('heart-03');
    expect(new Set(again.map(partOf)).size).toBe(again.length);
    expect(suggest({ ...ask, turn: 1 })[0]).not.toBe(suggest(ask)[0]);
  });
  it('is six different beats, its own groove first, and six more next time', () => {
    const one = suggestBeats('music', 'Guess the song'), two = suggestBeats('music', 'Guess the song', [], 1);
    expect(readBeat(one[0]).song).toBe('music');
    expect(new Set(one.map((b) => readBeat(b).song)).size).toBe(6);
    expect(two).not.toEqual(one);
  });
});
describe('a beat', () => {
  it('has as many ways as it says', () => {
    for (const f of FAMILIES) expect(new Set(Array.from({ length: BEAT_WAYS }, (_, w) => JSON.stringify(readBeat(beatCode(f, w))))).size).toBe(BEAT_WAYS);
    expect(readBeat('football')).toEqual({ song: 'football', shift: 0, tune: 0, speed: 1 });
    expect(quizBeat({ id: 'a', beat: 'music-03' })).toBe('music-03');
  });
});
/** The app is held to the same list (test/features/feed/looks_test.dart). */
describe('web and app agree', () => {
  it.each(cases.looks)('$title', ({ id, scene, title, answers, look }) => expect(quizLook({ id, scene, title }, answers)).toBe(look));
  it.each(cases.topics)('$name', ({ name, look }) => expect(topicLook(name)).toBe(look));
  it.each(cases.offers)('$text', ({ family, text, answers, used, turn, first }) => expect(suggest({ family, text, answers, used, turn }).slice(0, 8)).toEqual(first));
  it.each(cases.beats)('beats: $family $turn', ({ family, text, used, turn, beats }) => expect(suggestBeats(family, text, used, turn)).toEqual(beats));
});
