import { describe, expect, it } from 'vitest';
import en from '@/i18n/en.json';
import fr from '@/i18n/fr.json';
import { blocksOf, findArticles, helpWords, KINDS, mergeTalk, nextPage, olderTalk, paymentWords, stateWords, TOPICS, waitWords, type Article, type Line, type Payment, type Talk } from './help-rules';

const article = (slug: string, title: string, body: string): Article => ({ slug, topic: 'money', goes: '', title, body });
const line = (id: number, body = `line ${id}`, x: Partial<Line> = {}): Line => ({ id, team: false, body, picture: null, at: '', name: null, ...x });
const talk = (lines: Line[], x: Partial<Talk> = {}): Talk => ({ id: 't', no: 1001, kind: 'money', state: 'open', stars: null, at: '', mine: true, more: false, lines, agent: null, payment: null, ...x });
const pay = (type: string, sender: string, receiver = sender): Payment => ({ id: 'p', type: `TransactionType.${type}`, reference: 'r', coins: 1, sender: `TransactionStatus.${sender}`, receiver: `TransactionStatus.${receiver}`, at: '' });

describe('the help centre', () => {
  it('has its words in both languages', () => {
    const keys = [...KINDS.flatMap((k) => [`hc_${k}`, `hc_hint_${k}`]), ...TOPICS.map((x) => `hc_topic_${x}`), ...(['open', 'asked', 'done'] as const).map(stateWords), ...[10, 90, 3000].map((m) => waitWords(m)![0]),
      ...['Tell.short', 'Tell.long', 'Tell.email', 'Tell.too_many', 'Tell.picture', 'Tell.taken', 'Tell.no_person', 'offline', 'what?', null].map(helpWords),
      ...['top_up', 'withdraw', 'quiz', 'participation', 'buy_in', 'payment', 'odd'].flatMap((x) => ['success', 'pending', 'failed', 'cancelled', 'odd'].flatMap((s) => Object.values(paymentWords(pay(x, s)))))];
    for (const words of [en, fr] as Record<string, string>[]) expect([...new Set(keys)].filter((k) => !words[k])).toEqual([]);
  });
  it('says "check your connection" only when there was no answer', () => {
    expect(helpWords('offline')).toBe('hc_offline');
    expect(helpWords('failed')).not.toBe('hc_offline');
  });
  it('promises a time only when it is known', () => {
    expect(waitWords(null)).toBeNull();
    expect(waitWords(3)).toEqual(['hc_wait_minutes', 5]);
    expect(waitWords(61)).toEqual(['hc_wait_hours', 2]);
    expect(waitWords(60 * 30)).toEqual(['hc_wait_days', 2]);
  });
  it('finds answers from ordinary words, with or without accents', () => {
    const list = [article('late', 'My withdrawal has not arrived', 'Open Payment'), article('coins', 'I paid, but my coins are not here', 'Most bank transfers arrive in minutes'), article('pin', 'J’ai oublié mon code PIN', 'Profil')];
    expect(findArticles(list, 'where are my coins').map((a) => a.slug)).toEqual(['coins']);
    expect(findArticles(list, 'withdraw late').map((a) => a.slug)[0]).toBe('late');
    expect(findArticles(list, 'OUBLIE pin').map((a) => a.slug)).toEqual(['pin']);
    expect(findArticles(list, 'is the')).toEqual([]);
    expect(findArticles(list, 'football')).toEqual([]);
  });
  it('draws steps as steps', () => {
    expect(blocksOf('Hello.\n1. One\n2. Two\n- a\n- b\nBye.')).toEqual([{ type: 'p', items: ['Hello.'] }, { type: 'ol', items: ['One', 'Two'] }, { type: 'ul', items: ['a', 'b'] }, { type: 'p', items: ['Bye.'] }]);
  });
  it('a talk keeps older lines, takes new ones, and never shows a sent line twice', () => {
    const held = talk([line(1), line(2), line(-1, 'mine', { going: 'sending' }), line(-2, 'not gone', { going: 'failed' }), line(-3, 'gone', { going: 'sent' })], { more: true });
    const now = mergeTalk(held, talk([line(2), line(3, 'an answer', { team: true }), line(4, 'mine'), line(5, 'gone')], { state: 'asked' }));
    expect(now.lines.map((l) => l.body)).toEqual(['line 1', 'line 2', 'an answer', 'mine', 'gone', 'not gone']);
    expect(now.state).toBe('asked');
    expect(now.more).toBe(true);
    // The same words sent twice are two lines.
    expect(mergeTalk(talk([line(2, 'ok'), line(-1, 'ok', { going: 'sending' })]), talk([line(2, 'ok')])).lines.length).toBe(2);
    expect(olderTalk(talk([line(3)]), talk([line(1), line(2), line(3)])).lines.map((l) => l.id)).toEqual([1, 2, 3]);
  });
  it('the next page never repeats one', () => {
    expect(nextPage({ items: [{ id: 'c' }], next: { at: '3', id: 'c' } }, { items: [{ id: 'c' }, { id: 'b' }], next: null }).items.map((x) => x.id)).toEqual(['c', 'b']);
  });
  it('a payment reads the side that matters', () => {
    expect(paymentWords(pay('withdraw', 'success', 'pending')).state).toBe('tx_status_pending');
    expect(paymentWords(pay('top_up', 'failed', 'pending')).state).toBe('tx_status_failed');
    expect(paymentWords(pay('quiz', 'success', 'failed')).state).toBe('tx_status_returned');
  });
});
