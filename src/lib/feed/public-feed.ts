/**
 * The feed for people with no account (_public_01 `feed_public`), read on the web server with the public key. The answer is the
 * same for everyone, so it is kept a minute: a million visitors cost the database one question a minute per page of cards.
 * null: it could not be read.
 */
import type { FeedAnswer, FeedCard } from './feed-rules';
import { dressedCard } from '@/lib/pictures/dressed';

export type PublicFeed = { cards: FeedCard[]; more: boolean };
export type PublicQuiz = { card: FeedCard; answers: FeedAnswer[] };
export const FEED_PAGES = 50;
export const feedLang = (l: string | null | undefined): 'en' | 'fr' => (l === 'fr' ? 'fr' : 'en');

async function ask<T extends { status: string }>(fn: string, args: Record<string, unknown>): Promise<T | null> {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL, key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !key) return null;
  try {
    const res = await fetch(`${url}/rest/v1/rpc/${fn}`, {
      method: 'POST',
      headers: { apikey: key, Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' },
      body: JSON.stringify(args),
      next: { revalidate: 60 },
      signal: AbortSignal.timeout(6000),
    });
    const data = res.ok ? ((await res.json()) as T) : null;
    return data?.status === 'Feed.ok' ? data : null;
  } catch { return null; }
}

/** `about`: one subject only (_search_02), for a phone that keeps answering it. */
export const readPublicFeed = async (lang: string, page: number, about: string | null = null) => {
  const r = await ask<PublicFeed & { status: string }>('feed_public', { p_locale: feedLang(lang), p_page: page, ...(about ? { p_about: about } : {}) });
  return r && { ...r, cards: r.cards.map(dressedCard) };
};
/** A shared quiz that is also in the feed: its picture, its beat and its answers, on the `question` that was shared (readQuestion). null for a challenge between friends. */
export const readPublicQuiz = async (code: string, lang: string, question: string | null = null) => {
  const to = { p_code: code, p_locale: feedLang(lang) }, read = (args: Record<string, unknown>) => ask<PublicQuiz & { status: string }>('feed_public_quiz', args);
  const r = (question && (await read({ ...to, p_question: question }))) || (await read(to));
  return r && { ...r, card: dressedCard(r.card) };
};
