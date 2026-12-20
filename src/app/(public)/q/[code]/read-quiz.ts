/**
 * A shared quiz as the server sees it for link previews (page title and the share card): read with
 * the public key, no session, through share_get_quiz. Cached a minute, so a busy link costs little
 * and a preview is at most a minute behind.
 */
export type QuizPreview = { title: string; owner: string; plays: number; image: string | null };

export async function readQuiz(code: string): Promise<QuizPreview | null> {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !key || !/^[a-z0-9]{8}$/i.test(code)) return null;
  try {
    const res = await fetch(`${url}/rest/v1/rpc/share_get_quiz`, {
      method: 'POST',
      headers: { apikey: key, Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ p_code: code.toLowerCase() }),
      next: { revalidate: 60 },
    });
    if (!res.ok) return null;
    const q = await res.json();
    return { title: q.title, owner: q.owner?.names ?? '', plays: q.plays ?? 0, image: q.owner?.image ?? null };
  } catch {
    return null;
  }
}
