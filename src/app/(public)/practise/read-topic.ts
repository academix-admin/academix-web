/** A practice topic's name and how many questions it has, read on the web server for the page's title and link preview. null: not known. */
export type TopicPreview = { name: string; questions: number };
export async function readTopic(topicId: string, lang: 'en' | 'fr' = 'en'): Promise<TopicPreview | null> {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL, key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !key || !/^[0-9a-f-]{36}$/i.test(topicId)) return null;
  for (let skip = 0; skip < 500; skip += 50) {
    try {
      // The first read of the day can take ten seconds; after it the names are kept a day, since a topic's name hardly ever changes.
      const res = await fetch(`${url}/rest/v1/rpc/practice_public_topics`, {
        method: 'POST',
        headers: { apikey: key, Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({ p_locale: lang, p_skip: skip, p_limit_by: 50 }),
        next: { revalidate: 86_400 },
        signal: AbortSignal.timeout(15_000),
      });
      const d = res.ok ? ((await res.json()) as { topics?: { topics_id: string; topics_identity: string; questions: number }[]; more?: boolean }) : null;
      const t = d?.topics?.find((x) => x.topics_id === topicId.toLowerCase());
      if (t) return { name: t.topics_identity, questions: t.questions };
      if (!d?.more) return null;
    } catch { return null; }
  }
  return null;
}
