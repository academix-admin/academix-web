import { describe, expect, it } from 'vitest';
import { addEvent, afterSend, dressProblem, feedErrorKey, feedMissing, feedTitle, KEEP_BEHIND, mergeCards, needsMore, verdict, visitorItems, type FeedCard, type FeedEvent, type FeedQuestion } from './feed-rules';
import { SCENE_KEYS, sceneOf } from '@/components/FeedScene/FeedScene';
import { BEATS } from './feed-sound';

const q = (id: string, percent: number | null = null): FeedQuestion => ({ id, body: id, note: null, percent, correct: `${id}a`, options: [] });
const card = (id: string) => ({ id: `z${id}`, question: q(id) }) as FeedCard;

describe('the feed', () => {
  it('asks for more before the end', () => {
    expect(needsMore(6, 1)).toBe(false);
    expect(needsMore(6, 2)).toBe(true);
    expect(needsMore(0, 0)).toBe(true);
  });
  it('never shows a question twice and drops what is far behind', () => {
    expect(mergeCards([card('1')], [card('1'), card('2')], 0).cards.map((c) => c.question.id)).toEqual(['1', '2']);
    const many = Array.from({ length: 50 }, (_, i) => card(String(i)));
    const r = mergeCards(many, [card('new')], 45);
    expect(r.dropped).toBe(45 - KEEP_BEHIND);
    expect(r.cards[45 - r.dropped].question.id).toBe('45');
    expect(r.cards.at(-1)!.question.id).toBe('new');
  });
  it('tells the server once per question, the first answer winning', () => {
    let e: FeedEvent[] = [];
    e = addEvent(e, { q: '1', k: 'show' });
    e = addEvent(e, { q: '1', k: 'answer', o: 'a' });
    e = addEvent(e, { q: '1', k: 'answer', o: 'b' });
    e = addEvent(e, { q: '1', k: 'skip' });
    expect(e).toEqual([{ q: '1', k: 'answer', o: 'a' }]);
    for (let i = 0; i < 150; i++) e = addEvent(e, { q: `n${i}`, k: 'show' });
    expect(e.length).toBe(100);
  });
  it('keeps what happened while sending', () => {
    const sent: FeedEvent[] = [{ q: '1', k: 'show' }];
    expect(afterSend(addEvent(sent, { q: '2', k: 'skip' }), sent)).toEqual([{ q: '2', k: 'skip' }]);
    expect(afterSend(addEvent(sent, { q: '1', k: 'answer', o: 'a' }), sent)).toEqual([{ q: '1', k: 'answer', o: 'a' }]);
  });
  it('says how rare a right answer is only when it knows', () => {
    expect(verdict(q('1'), '1a').key).toBe('fd_right');
    expect(verdict(q('1', 30), '1a')).toEqual({ key: 'fd_right_few', n: '30' });
    expect(verdict(q('1', 80), '1a').key).toBe('fd_right');
    expect(verdict(q('1', 80), 'x')).toEqual({ key: 'fd_wrong_n', n: '80' });
  });
  it('needs a topic, a picture and a beat to post', () => {
    expect(dressProblem({ topic: null, scene: null, beat: null })).toBe('fd_need_topic');
    expect(dressProblem({ topic: 'food', scene: null, beat: null })).toBe('fd_need_picture');
    expect(dressProblem({ topic: 'food', scene: 'food', beat: null })).toBe('fd_need_beat');
    expect(dressProblem({ topic: 'food', scene: 'food', beat: 'food' })).toBeNull();
  });
  it('names a quiz after its first question when it has no title', () => {
    const d = { title: '', seconds: 20, questions: [{ body: 'x'.repeat(120), options: [] }] };
    expect(feedTitle(d).length).toBe(80);
    expect(feedTitle({ ...d, title: ' My quiz ' })).toBe('My quiz');
  });
  it('knows the server words', () => {
    expect(feedErrorKey('feed_beat_needed')).toBe('fd_need_beat');
    expect(feedErrorKey('whatever')).toBe('share_err_generic');
    expect(feedMissing('PGRST202')).toBe(true);
    expect(feedMissing('42501')).toBe(false);
  });
  it('has a picture and a beat for every topic', () => {
    expect([...BEATS].sort()).toEqual([...SCENE_KEYS].sort());
    expect(sceneOf('not-one')).toBe('world');
  });
});

describe("the visitor's feed", () => {
  const cards = Array.from({ length: 30 }, (_, i) => card(String(i)));
  const kinds = (lead: boolean, member: boolean) => visitorItems(cards, lead, member).map((x) => x.kind);
  it('says what an account adds after 5 cards, then every 12, and never to a member', () => {
    expect(kinds(false, false).flatMap((k, i) => (k === 'join' ? [i] : []))).toEqual([5, 18, 31]);
    expect(kinds(false, true)).not.toContain('join');
    expect(kinds(false, false).filter((k) => k === 'card')).toHaveLength(30);
  });
  it('puts the quiz they were sent first, even before any card has come', () => {
    expect(kinds(true, false)[0]).toBe('lead');
    expect(visitorItems([], true, false)).toEqual([{ kind: 'lead' }]);
  });
});
