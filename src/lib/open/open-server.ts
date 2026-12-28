import { listAsk } from '@/lib/public-lists';
import { ALL_OPEN, readOpen, type Open } from './open-rules';

/** What is open for a visitor, read on the web server and kept a minute, so the front page never shows a prize and then takes it back. */
export async function openOnServer(): Promise<Open> {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL, key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY, ask = listAsk('open', new URLSearchParams())!;
  if (!url || !key) return ALL_OPEN;
  try {
    const res = await fetch(`${url}/rest/v1/rpc/${ask.fn}`, { method: 'POST', headers: { apikey: key, Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' }, body: JSON.stringify(ask.args), next: { revalidate: ask.keep }, signal: AbortSignal.timeout(8_000) });
    return (res.ok && readOpen(await res.json())) || ALL_OPEN;
  } catch { return ALL_OPEN; }
}
