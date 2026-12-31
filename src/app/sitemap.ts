import type { MetadataRoute } from 'next';
import { helpOnServer } from '@/lib/help/help-server';
import { getSiteUrl } from '@/lib/site-url';
import { STORIES } from '@/lib/story/story-rules';
import { GAMES } from '@/lib/games/game-rules';

export const revalidate = 3600;

export default async function sitemap(): Promise<MetadataRoute.Sitemap> {
  const answers = ((await helpOnServer())?.articles ?? []).map((a) => `/help/${a.slug}`);
  return ['/', '/play', '/tonight', '/practise', '/try/quiz', '/try/group', '/story', ...STORIES.map((s) => `/story/${s.id}`), '/games', ...GAMES.map((g) => `/games/${g.id}`), '/about', '/instructions', '/rules', '/rates', '/payout', '/rewards', '/help', ...answers, '/privacy', '/terms']
    .map((path) => ({ url: `${getSiteUrl()}${path}`, changeFrequency: path === '/tonight' || path === '/play' ? 'daily' : 'monthly', priority: path === '/' ? 1 : 0.6 }));
}
