import { NextResponse, type NextRequest } from 'next/server';
import { FEED_PAGES, feedLang, readPublicFeed } from '@/lib/feed/public-feed';

/** More cards for a visitor's feed: /api/feed?l=fr&p=2, or one subject's with &s=Physics. Held at the edge, so only the first asker in a minute reaches the database. */
export async function GET(req: NextRequest) {
  const lang = feedLang(req.nextUrl.searchParams.get('l'));
  const page = Number(req.nextUrl.searchParams.get('p') ?? 0);
  if (!Number.isInteger(page) || page < 0 || page >= FEED_PAGES) return NextResponse.json({ cards: [], more: false }, { headers: { 'Cache-Control': 'public, s-maxage=86400' } });
  const about = req.nextUrl.searchParams.get('s');
  if (about !== null && !/^[A-Za-z0-9: ]{3,60}$/.test(about)) return NextResponse.json({ cards: [], more: false }, { headers: { 'Cache-Control': 'public, s-maxage=86400' } });
  const feed = await readPublicFeed(lang, page, about);
  if (!feed) return NextResponse.json({ error: 'unavailable' }, { status: 503, headers: { 'Cache-Control': 'no-store' } });
  return NextResponse.json({ cards: feed.cards, more: feed.more }, { headers: { 'Cache-Control': 'public, max-age=30, s-maxage=60, stale-while-revalidate=600' } });
}
