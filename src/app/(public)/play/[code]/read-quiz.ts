/**
 * A shared quiz as the server sees it for link previews (page title and the share card): read with
 * the public key, no session, through share_get_quiz. Cached a minute, so a busy link costs little
 * and a preview is at most a minute behind.
 */
import type { ShareQuiz } from '@/lib/share/share-service';

export type QuizPreview = { title: string; owner: string; plays: number; image: string | null };

/** The whole public answer (nobody signed in), so the page can draw before the browser has asked anything. */
export async function readSharedQuiz(code: string): Promise<ShareQuiz | null> {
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
    return (await res.json()) as ShareQuiz;
  } catch {
    return null;
  }
}

export async function readQuiz(code: string): Promise<QuizPreview | null> {
  const q = await readSharedQuiz(code);
  return q && { title: q.title, owner: q.owner?.names ?? '', plays: q.plays ?? 0, image: q.owner?.image ?? null };
}
