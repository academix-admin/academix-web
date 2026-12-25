import type { MetadataRoute } from 'next';
import { getSiteUrl } from '@/lib/site-url';

export default function sitemap(): MetadataRoute.Sitemap {
  return ['/', '/tonight', '/practise', '/try/quiz', '/try/group', '/about', '/instructions', '/rules', '/rates', '/payout', '/rewards', '/help', '/privacy', '/terms']
    .map((path) => ({ url: `${getSiteUrl()}${path}`, changeFrequency: path === '/tonight' ? 'daily' : 'monthly', priority: path === '/' ? 1 : 0.6 }));
}
