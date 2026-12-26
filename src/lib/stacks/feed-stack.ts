import { useCallback, useEffect, useRef } from 'react';
import { StateStack, useAtom, useDemandState } from '@academix-admin/state-stack';
import { useToast } from '@academix-admin/toast';
import { useLanguage } from '@/context/LanguageContext';
import { settle } from '@/lib/settle';
import { useUserData } from './user-stack';
import { feedDevice, feedService, type FeedFound } from '@/lib/feed/feed-service';
import { addEvent, afterSend, feedMissing, mergeCards, needsMore, type FeedAnswer, type FeedCard, type FeedEvent, type FeedMode, type FeedQuiz, type FeedTopic } from '@/lib/feed/feed-rules';

const SCOPE = 'secondary_flow';

/** What the Quiz tab shows: the feed for you, from people you follow, or the games. Remembered on this device. */
export type QuizTab = FeedMode | 'games';
export function useQuizTab() {
  const [tab, , setTab] = useDemandState<QuizTab>('you', { key: 'quiz-tab', scope: SCOPE });
  return [tab, setTab] as const;
}
/**
 * Follow, on every screen that offers it: it turns in the tap, every other place showing this person turns with it, and it is
 * saved after (`settle`). `was` is what the server last said.
 */
export function useFollow(id: string, was: boolean) {
  const { t } = useLanguage();
  const toast = useToast();
  const { userData } = useUserData();
  const key = `follow:${userData?.usersId ?? 'none'}:${id}`;
  const [mine, setMine] = useAtom<boolean | null>(key, null);
  const on = mine ?? was;
  const turn = useCallback(async () => {
    if (!(await settle(key, on, !on, setMine, () => feedService.follow(id)))) toast.show({ id: 'fd-mark', tone: 'error', message: t('fd_not_saved') });
  }, [key, id, on, setMine, toast, t]);
  return [on, turn] as const;
}
/** Open the feed on this quiz, once (after posting one; from Home). */
export const useFeedIntent = () => useAtom<string | null>('quiz-feed-first', null);

/** 'off': this database has no feed yet, so the Quiz tab is the games page alone. Remembered, and asked again each visit. */
export type FeedTopics = { state: 'loading' | 'off' | 'failed' | 'ready'; chosen: boolean; topics: FeedTopic[] };
const NO_TOPICS: FeedTopics = { state: 'loading', chosen: false, topics: [] };
export function useFeedTopics(usersId: string | null | undefined, lang: string) {
  const key = `feed-topics:${usersId ?? 'none'}:${lang}`;
  const [topics, demand, set] = useDemandState<FeedTopics>(NO_TOPICS, { key, scope: SCOPE, deps: [key] });
  const read = useCallback(() => {
    if (!usersId) return;
    demand(async ({ get, set: put }) => {
      const r = await feedService.topics(lang);
      if (r.ok) put({ state: 'ready', chosen: r.data.chosen, topics: r.data.topics });
      else if (feedMissing(r.code)) put({ ...NO_TOPICS, state: 'off' });
      else if (get().state === 'loading' || get().state === 'failed') put({ ...NO_TOPICS, state: 'failed' });
    });
  }, [usersId, lang, demand]);
  const reload = useCallback(() => { StateStack.core.resetDemand(SCOPE, key); read(); }, [key, read]);
  useEffect(() => { read(); }, [read]);
  const pick = useCallback(async (keys: string[]): Promise<boolean> => {
    const r = await feedService.pick(keys);
    if (r.ok) set((t) => ({ ...t, chosen: true, topics: t.topics.map((x) => ({ ...x, picked: keys.includes(x.key) })) }));
    return r.ok;
  }, [set]);
  return { topics, reload, pick };
}

export type FeedState = { cards: FeedCard[]; at: number; picked: Record<string, string>; status: 'loading' | 'ready' | 'failed'; ended: boolean; following: boolean };
const EMPTY: FeedState = { cards: [], at: 0, picked: {}, status: 'loading', ended: false, following: true };
const busy = new Set<string>();   // one request per feed at a time

/**
 * The feed itself. Cards stay in memory for the sitting, so leaving the tab and coming back is the same card. What was seen and
 * answered waits on this device and rides along with the next request; `flush` sends it when the page goes away.
 */
export function useFeed(usersId: string | null | undefined, lang: string, mode: FeedMode) {
  const key = `feed:${usersId ?? 'none'}:${lang}:${mode}`;
  const [feed, demand, set] = useDemandState<FeedState>(EMPTY, { key, scope: SCOPE, persist: false, deps: [key] });
  const ref = useRef(feed);
  ref.current = feed;

  const load = useCallback((opts: { fresh?: boolean; first?: string | null } = {}) => {
    if (!usersId || busy.has(key)) return;
    busy.add(key);
    StateStack.core.resetDemand(SCOPE, key);
    demand(async ({ get, set: put }) => {
      try {
        const start = opts.fresh || opts.first ? EMPTY : { ...get(), status: 'loading' as const };
        put(start);
        const sent = feedDevice.read(usersId);
        const r = await feedService.next(lang, mode, start.cards.map((c) => c.question.id).slice(-200), sent, opts.first ?? null);
        const now = get();
        if (!r.ok) { put({ ...now, status: 'failed' }); return; }
        feedDevice.write(usersId, afterSend(feedDevice.read(usersId), sent));
        const { cards, dropped } = mergeCards(now.cards, r.data.cards, now.at);
        put({ ...now, cards, at: Math.max(0, now.at - dropped), status: 'ready', ended: r.data.cards.length === 0, following: r.data.following });
      } finally { busy.delete(key); }
    });
  }, [usersId, key, lang, mode, demand]);

  const note = useCallback((e: FeedEvent) => { if (usersId) feedDevice.write(usersId, addEvent(feedDevice.read(usersId), e)); }, [usersId]);
  const flush = useCallback(() => {
    if (!usersId) return;
    const sent = feedDevice.read(usersId);
    if (sent.length) void feedService.sync(sent).then((r) => { if (r.ok) feedDevice.write(usersId, afterSend(feedDevice.read(usersId), sent)); });
  }, [usersId]);

  const goTo = useCallback((at: number) => {
    const f = ref.current;
    if (at === f.at || at < 0 || at >= f.cards.length) return;
    set((s) => ({ ...s, at }));
    if (needsMore(f.cards.length, at) && !f.ended && f.status !== 'loading') load();
  }, [set, load]);
  const answer = useCallback((card: FeedCard, option: string) => {
    set((s) => (s.picked[card.question.id] ? s : { ...s, picked: { ...s.picked, [card.question.id]: option } }));
    note({ q: card.question.id, k: 'answer', o: option });
  }, [set, note]);
  /** Every card of a quiz (or of a maker) changes together: a like, a save, a follow. */
  const patch = useCallback((which: (c: FeedCard) => boolean, change: (c: FeedCard) => FeedCard) => {
    set((s) => ({ ...s, cards: s.cards.map((c) => (which(c) ? change(c) : c)) }));
  }, [set]);
  /** Not interested, or reported: its cards still ahead go too. */
  const drop = useCallback((quizId: string) => {
    set((s) => ({ ...s, cards: s.cards.filter((c, i) => i < s.at || c.id !== quizId) }));
  }, [set]);

  return { feed, load, note, flush, goTo, answer, patch, drop };
}

export type Loaded<T> = { data: T | null; state: 'loading' | 'ready' | 'failed' };
function useRead<T>(key: string, enabled: boolean, read: () => Promise<{ ok: true; data: T } | { ok: false }>) {
  const [state, demand, set] = useDemandState<Loaded<T>>({ data: null, state: 'loading' }, { key, scope: SCOPE, persist: false, deps: [key] });
  const load = useCallback(() => {
    if (!enabled) return;
    demand(async ({ get, set: put }) => {
      if (!get().data) put({ data: null, state: 'loading' });
      const r = await read();
      put(r.ok ? { data: r.data, state: 'ready' } : { data: get().data, state: get().data ? 'ready' : 'failed' });
    });
  }, [enabled, demand, read]);
  useEffect(() => { load(); }, [load]);
  const reload = useCallback(() => { StateStack.core.resetDemand(SCOPE, key); load(); }, [key, load]);
  return { state, reload, set };
}

export function useFeedSearch(lang: string, text: string, enabled = true) {
  const read = useCallback(() => feedService.search(lang, text), [lang, text]);
  const { state, reload } = useRead<FeedFound>(`feed-search:${lang}:${text.toLowerCase()}`, enabled, read);
  return { found: state, reload };
}
export function useFeedQuiz(quizId: string, lang: string) {
  const read = useCallback(() => feedService.open(quizId, lang), [quizId, lang]);
  const { state, reload } = useRead<{ quiz: FeedQuiz; answers: FeedAnswer[] }>(`feed-quiz:${quizId}:${lang}`, Boolean(quizId), read);
  return { opened: state, reload };
}
export function useFeedList(lang: string, kind: 'saved' | 'mine' | 'maker', maker: string | null = null, enabled = true) {
  const read = useCallback(() => feedService.list(lang, kind, maker), [lang, kind, maker]);
  const { state, reload, set } = useRead<{ quizzes: FeedQuiz[]; before: string | null }>(`feed-list:${lang}:${kind}:${maker ?? ''}`, enabled, read);
  const more = useCallback(async () => {
    const before = state.data?.before;
    if (!before) return;
    const r = await feedService.list(lang, kind, maker, before);
    if (r.ok) set((s) => ({ ...s, data: { quizzes: [...(s.data?.quizzes ?? []), ...r.data.quizzes.filter((q) => !s.data?.quizzes.some((x) => x.id === q.id))], before: r.data.before } }));
  }, [state.data?.before, lang, kind, maker, set]);
  return { list: state, reload, more };
}
