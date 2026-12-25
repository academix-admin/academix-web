/**
 * Tonight's game as anyone sees it (_launch_05 `tonight_public`), read on the server with the public key and kept a
 * minute, so a link in a busy group costs little. null: could not be read (or the server does not have it yet).
 */
export type Tonight = {
  status: string; topic: string | null; starts_at: string | null; price: number | null; questions: number | null;
  min_players: number | null; players: number | null; started: boolean | null;
  from: { username: string; name: string; image: string | null } | null;
};

export async function readTonight(locale: string, ref?: string | null): Promise<Tonight | null> {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !key) return null;
  const from = ref && /^[a-z0-9._]{3,30}$/i.test(ref) ? ref : null;
  try {
    const res = await fetch(`${url}/rest/v1/rpc/tonight_public`, {
      method: 'POST',
      headers: { apikey: key, Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ p_locale: locale, p_ref: from }),
      next: { revalidate: 60 },
      signal: AbortSignal.timeout(6000),
    });
    return res.ok ? ((await res.json()) as Tonight) : null;
  } catch { return null; }
}
