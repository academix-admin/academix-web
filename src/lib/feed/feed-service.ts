import { dressed, dressedCard, dressedOpen } from '@/lib/pictures/dressed';
import { quizLook } from '@/lib/pictures/looks';
import { supabaseBrowser } from '@/lib/supabase/client';
import type { SealKind } from '@/components/Seal/Seal';
import { draftPayload, type DraftQuiz } from '@/lib/share/share-rules';
import { feedTitle, tasted, type Taste, type FeedAnswer, type FeedCard, type FeedDress, type FeedEvent, type FeedMode, type FeedQuiz, type FeedTopic } from './feed-rules';

/** The feed's server calls (`feed_*`, supabase-export/schema/_feed_01_quiz_feed.sql). Accounts only. */
export type FeedPerson = { id: string; username: string; name: string; image: string | null; quizzes: number; seal?: SealKind; following: boolean };
export type FeedTopicFound = { id: string; name: string; image: string | null };
export type FeedFound = { rising: boolean; state?: string | null; quizzes: FeedQuiz[]; people: FeedPerson[]; topics?: FeedTopicFound[] };
export type FeedCheckItem = { id: string; topic: string; subject: string; question: string; options: { text: string; correct: boolean }[]; note: string | null };
export type FeedAskedItem = { id: string; title: string; topic: string; scene: string; username: string; seal: SealKind; questions: { body: string; note: string | null; options: { text: string; correct: boolean }[] }[] };
export type Result<T> = { ok: true; data: T } | { ok: false; error: string; code?: string };

async function call<T>(fn: string, args: Record<string, unknown> = {}): Promise<Result<T>> {
  const { data, error } = await supabaseBrowser.rpc(fn, args);
  if (error) return { ok: false, error: error.message, code: error.code };
  if (data?.status !== 'Feed.ok') return { ok: false, error: String(data?.status ?? 'none') };
  return { ok: true, data: data as T };
}

/** What arrived, with each quiz in its own picture and beat. */
async function then<T>(r: Promise<Result<T>>, f: (d: T) => T): Promise<Result<T>> { const v = await r; return v.ok ? { ok: true, data: f(v.data) } : v; }

export const feedService = {
  topics: (lang: string) => call<{ chosen: boolean; topics: FeedTopic[] }>('feed_topics', { p_locale: lang }),
  pick: (topics: string[]) => call('feed_pick', { p_topics: topics }),
  next: (lang: string, mode: FeedMode, have: string[], events: FeedEvent[], first: string | null) =>
    then(call<{ cards: FeedCard[]; following: boolean }>('feed_next', { p_locale: lang, p_mode: mode, p_have: have, p_events: events, p_first: first, p_limit: 6 }), (d) => ({ ...d, cards: d.cards.map(dressedCard) })),
  sync: (events: FeedEvent[]) => call('feed_sync', { p_events: events }),
  open: (quizId: string, lang: string) => then(call<{ quiz: FeedQuiz; answers: FeedAnswer[] }>('feed_open', { p_quiz: quizId, p_locale: lang }), (d) => ({ ...d, quiz: dressedOpen(d.quiz, d.answers ?? []) })),
  mark: (quizId: string, kind: 'like' | 'save' | 'share' | 'play' | 'hide' | 'report', on = true, note: string | null = null) =>
    call('feed_mark', { p_quiz: quizId, p_kind: kind, p_on: on, p_note: note }),
  make: (d: DraftQuiz, dress: FeedDress, lang: string) =>
    call<{ quiz_id: string; code: string }>('feed_make', { ...draftPayload({ ...d, title: feedTitle(d) }), p_topic: dress.topic, p_scene: dress.scene, p_beat: dress.beat, p_locale: lang }),
  takeDown: (quizId: string) => call('feed_take_down', { p_quiz: quizId }),
  search: (lang: string, text: string) => then(call<FeedFound>('feed_search', { p_locale: lang, p_text: text }), (d) => ({ ...d, quizzes: d.quizzes.map((q) => dressed(q)) })),
  list: (lang: string, kind: 'saved' | 'mine' | 'maker', maker: string | null = null, before: string | null = null) =>
    then(call<{ quizzes: FeedQuiz[]; before: string | null }>('feed_list', { p_locale: lang, p_kind: kind, p_maker: maker, p_before: before }), (d) => ({ ...d, quizzes: d.quizzes.map((q) => dressed(q)) })),
  checkQueue: () => call<{ ready: boolean; live: Record<string, number>; items: FeedCheckItem[] }>('feed_check_queue', { p_topic: null, p_limit: 20 }),
  checkDecide: (draftId: string, good: boolean) => call<{ good: number; posted: boolean }>('feed_check_decide', { p_draft: draftId, p_good: good }),
  /** The shield, asked for by a quiz's maker (_marks_01). */
  ask: (quizId: string) => call('feed_ask_check', { p_quiz: quizId }),
  askQueue: () => then(call<{ items: FeedAskedItem[] }>('feed_ask_queue', { p_limit: 10 }), (d) => ({ items: d.items.map((x) => ({ ...x, scene: quizLook(x, x.questions.flatMap((q) => q.options.map((o) => o.text))) })) })),
  askDecide: (quizId: string, good: boolean) => call('feed_ask_decide', { p_quiz: quizId, p_ok: good }),
  /** The existing follow (creators), on or off. Returns what it is now, or null when it could not be asked. */
  async follow(makerId: string): Promise<boolean | null> {
    const { data, error } = await supabaseBrowser.rpc('change_creator_follow_status', { p_creator_id: makerId });
    return error || !data?.status ? null : data.status === 'FollowStatus.followed';
  },
};

/** What the server has not heard yet, kept on this device so a closed tab or a dead network loses nothing. */
export type FeedWant = { quiz: string; do: 'like' | 'save' | 'follow' };
const SEEN = 'ax:feed-answered', WANT = 'ax:feed-want', TASTE = 'ax:feed-taste';
const key = (usersId: string) => `ax:feed-events:${usersId}`;
export const feedDevice = {
  /** A visitor's subjects, on this phone only. */
  taste(): Taste {
    try { const v = JSON.parse(localStorage.getItem(TASTE) ?? '{}'); return v && typeof v === 'object' && !Array.isArray(v) ? v : {}; } catch { return {}; }
  },
  addTaste(subject: string | null | undefined, by: number) {
    if (subject) try { localStorage.setItem(TASTE, JSON.stringify(tasted(feedDevice.taste(), subject, by))); } catch { /* the feed stays everybody's */ }
  },
  read(usersId: string): FeedEvent[] {
    try { const v = JSON.parse(localStorage.getItem(key(usersId)) ?? '[]'); return Array.isArray(v) ? v : []; } catch { return []; }
  },
  /** A visitor's answered questions, so coming back starts on something new. */
  answered(): string[] { try { const v = JSON.parse(localStorage.getItem(SEEN) ?? '[]'); return Array.isArray(v) ? v : []; } catch { return []; } },
  addAnswered(id: string) { try { localStorage.setItem(SEEN, JSON.stringify([...feedDevice.answered().filter((x) => x !== id), id].slice(-400))); } catch { /* storage off */ } },
  /** What a visitor reached for that needs an account. Read once, by the feed they see after signing up. */
  want(w: FeedWant) { try { localStorage.setItem(WANT, JSON.stringify({ ...w, at: Date.now() })); } catch { /* storage off */ } },
  takeWant(): FeedWant | null {
    try {
      const w = JSON.parse(localStorage.getItem(WANT) ?? 'null');
      localStorage.removeItem(WANT);
      return w?.quiz && Date.now() - w.at < 86_400_000 ? w : null;
    } catch { return null; }
  },
  write(usersId: string, events: FeedEvent[]) { try { localStorage.setItem(key(usersId), JSON.stringify(events)); } catch { /* storage off */ } },
};
