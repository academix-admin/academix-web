import { useCallback, useEffect, useRef, useState } from 'react';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { feedDevice } from '@/lib/feed/feed-service';
import { mergeCards, mixIn, topSubject, type FeedCard } from '@/lib/feed/feed-rules';
import type { PublicFeed } from '@/lib/feed/public-feed';

const SCOPE = 'public_flow';
type State = { cards: FeedCard[]; picked: Record<string, string>; page: number; own?: Record<string, number>; more: boolean; status: 'loading' | 'ready' | 'failed' };
const busy = new Set<string>();

/**
 * The visitor's feed: the first cards come with the page, the rest from /api/feed. Nothing is written anywhere but this device.
 * `place` keeps the shared quiz's feed apart from /play, so coming back is the same card. `sent`: a shared question, kept in front.
 */
export function usePublicFeed(lang: string, place: string, first: PublicFeed | null, sent?: string) {
  const key = `public-feed:${place}:${lang}`;
  const start: State = first?.cards.length ? { cards: first.cards, picked: {}, page: 1, more: first.more, status: 'ready' } : { cards: [], picked: {}, page: 0, more: true, status: 'loading' };
  const [held, demand, set] = useDemandState<State>(start, { key, scope: SCOPE, persist: false, deps: [key] });
  // The web server keeps held state between visitors: it would draw the first one's cards for everyone after, and the browser would swap them.
  const feed = typeof window === 'undefined' ? start : held;
  const ref = useRef(feed); ref.current = feed;

  const load = useCallback(() => {
    if (busy.has(key)) return;
    busy.add(key);
    StateStack.core.resetDemand(SCOPE, key);
    demand(async ({ get, set: put }) => {
      try {
        const now = get();
        put({ ...now, status: 'loading' });
        // Everybody's next page and, once this phone has shown what it likes, a page of that subject in between.
        const taste = feedDevice.taste(), about = topSubject(taste), at = (about && now.own?.[about]) || 0;
        const ask = (q: string) => fetch(`/api/feed?l=${lang}&${q}`, { signal: AbortSignal.timeout(12_000) }).catch(() => null);
        const [res, mine] = await Promise.all([ask(`p=${now.page}`), about ? ask(`p=${at}&s=${encodeURIComponent(about)}`) : null]);
        if (!res?.ok) { put({ ...get(), status: 'failed' }); return; }
        const next = (await res.json()) as PublicFeed, own = mine?.ok ? ((await mine.json()) as PublicFeed) : null;
        const known = new Set(feedDevice.answered());
        const fresh = mixIn(next.cards, own?.cards ?? [], taste).filter((c) => !known.has(c.question.id) || get().picked[c.question.id]);
        const s = get();
        put({ ...s, cards: mergeCards(s.cards, fresh, 0).cards, page: s.page + 1, own: about ? { ...s.own, [about]: at + 1 } : s.own, more: next.more, status: 'ready' });
      } finally { busy.delete(key); }
    });
  }, [key, lang, demand]);

  // Someone who has been here before starts on questions they have not answered. Until that is done (`ready`) the page's early script
  // keeps the first cards hidden for them (layout.tsx), so none is shown and taken away.
  const [ready, setReady] = useState(false);
  useEffect(() => {
    setReady(true);
    const s = ref.current;
    if (Object.keys(s.picked).length) return;
    const known = new Set(feedDevice.answered());
    const cards = s.cards.filter((c) => c.question.id === sent || !known.has(c.question.id));
    if (cards.length < s.cards.length) set((x) => ({ ...x, cards }));
    if (cards.length < 4 && s.more) load();
  }, [key]);

  const answer = useCallback((card: FeedCard, option: string) => {
    set((s) => (s.picked[card.question.id] ? s : { ...s, picked: { ...s.picked, [card.question.id]: option } }));
    feedDevice.addAnswered(card.question.id);
    feedDevice.addTaste(card.subject, option === card.question.correct ? 1 : 0.5);
  }, [set]);
  const patch = useCallback((quizId: string, change: (c: FeedCard) => FeedCard) => {
    set((s) => ({ ...s, cards: s.cards.map((c) => (c.id === quizId ? change(c) : c)) }));
  }, [set]);

  return { feed, load, answer, patch, ready };
}
