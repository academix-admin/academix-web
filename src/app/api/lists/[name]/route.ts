import { NextResponse, type NextRequest } from 'next/server';
import { listAsk } from '@/lib/public-lists';

const no = (status: number) => NextResponse.json({ error: status === 404 ? 'unknown' : 'unavailable' }, { status, headers: { 'Cache-Control': 'no-store' } });

/** A list every visitor sees the same: /api/lists/roles?l=fr. Kept at the edge; an old copy is shown while a new one is read. */
export async function GET(req: NextRequest, { params }: { params: Promise<{ name: string }> }) {
  const ask = listAsk((await params).name, req.nextUrl.searchParams);
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL, key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!ask) return no(404);
  if (!url || !key) return no(503);
  try {
    const res = await fetch(`${url}/rest/v1/rpc/${ask.fn}`, {
      method: 'POST',
      headers: { apikey: key, Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' },
      body: JSON.stringify(ask.args),
      cache: 'no-store',   // the edge keeps the copy (below). A second copy here was itself old when the edge came to refresh, so a change took two rounds to show
      signal: AbortSignal.timeout(18_000),
    });
    if (!res.ok) return no(503);
    return NextResponse.json(await res.json(), { headers: { 'Cache-Control': `public, max-age=30, s-maxage=${ask.keep}, stale-while-revalidate=86400` } });
  } catch { return no(503); }
}
