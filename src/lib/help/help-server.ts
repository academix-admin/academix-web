import type { HelpPublic } from './help-rules';

/** The help centre's public part, read on the web server and kept a minute, so search engines and slow phones get the answers in the page itself. */
export async function helpOnServer(lang: 'en' | 'fr' = 'en'): Promise<HelpPublic | null> {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL, key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !key) return null;
  try {
    const res = await fetch(`${url}/rest/v1/rpc/help_public`, { method: 'POST', headers: { apikey: key, Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' }, body: JSON.stringify({ p_locale: lang }), next: { revalidate: 60 }, signal: AbortSignal.timeout(8_000) });
    return res.ok ? ((await res.json()) as HelpPublic) : null;
  } catch { return null; }
}
