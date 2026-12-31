import { describe, it, expect } from 'vitest';
import en from '@/i18n/en.json';
import fr from '@/i18n/fr.json';
import { noticeDays, noticeView, type Notice } from './notice-rules';

const n = (kind: string, facts: Record<string, unknown> = {}, at = '2026-12-25T10:00:00Z'): Notice => ({ id: kind + at, kind, facts, at, read: false });

describe('what a notification says', () => {
  const all = [
    n('game_result', { pools_id: 'p', topic: 'History', won: 2100, rank: 1 }), n('game_result', { pools_id: 'p', topic: 'History', won: 0, rank: 5 }),
    n('game_result', { pools_id: 'p', topic: 'History', won: 0, rank: 0 }), n('game_cancelled', { topics_id: 't', topic: 'History' }), n('game_cancelled', { topics_id: 't', topic: 'History', why: 'nobody' }),
    n('top_up', { ok: true, amount: 978.5 }), n('top_up', { ok: false, amount: 1 }), n('withdraw', { ok: true, amount: 5 }), n('withdraw', { ok: false, amount: 5 }),
    n('pin_reset', { until: '2026-12-28T14:20:00Z' }), n('play_credit', { amount: 50, source: 'REFERRAL' }), n('play_credit', { amount: 50, source: 'REPORT' }),
    n('friend_request', { name: 'Ada' }), n('friend_accepted', { name: 'Ada' }), n('friend_joined', { name: 'Ada' }), n('tonight', { topic: 'History', joined: true }), n('tonight', { topic: 'History' }), n('team_answer', { tell: 't' }), n('desk_waiting', {}), n('money_watch', { n: 1 }), n('games_open', {}), n('password_changed'), n('pin_changed'),
    n('grow', { play: 'share_again', n: 7, title: 'Ada' }), n('grow', { play: 'make_one' }), n('grow', { play: 'how_is_it' }),
  ];
  it('has its words in both languages, with every blank filled', () => {
    for (const one of all) {
      const v = noticeView(one, 'en')!;
      for (const [key, args] of [[v.title, v.titleArgs], ...(v.body ? [[v.body, v.bodyArgs]] : [])] as [string, Record<string, string>][]) {
        for (const words of [en, fr] as Record<string, string>[]) {
          expect(words[key], key).toBeTruthy();
          for (const blank of words[key].match(/\{(\w+)\}/g) ?? []) expect(args[blank.slice(1, -1)], `${key} ${blank}`).toBeTruthy();
        }
      }
    }
  });
  it('a win names the prize and opens the result', () => {
    const v = noticeView(all[0], 'en')!;
    expect(v.titleArgs.amount).toBe('2,100');
    expect(v.to).toEqual({ page: 'quiz_result_page', params: { poolsId: 'p' } });
  });
  it('a kind this version does not know is left out', () => expect(noticeView(n('new_thing'), 'en')).toBeNull());
});

describe('the days', () => {
  it('today, yesterday, then the date; the year only when it is another', () => {
    const at = (y: number, m: number, d: number) => new Date(y, m, d, 9).toISOString();
    const days = noticeDays([n('a', {}, at(2026, 11, 25)), n('b', {}, at(2026, 11, 25)), n('c', {}, at(2026, 11, 24)), n('d', {}, at(2026, 11, 20)), n('e', {}, at(2025, 11, 20))],
      'en-GB', { today: 'Today', yesterday: 'Yesterday' }, new Date(2026, 11, 25, 12));
    expect(days.map((d) => `${d.day}:${d.items.length}`)).toEqual(['Today:2', 'Yesterday:1', '20 December:1', '20 December 2025:1']);
  });
});
