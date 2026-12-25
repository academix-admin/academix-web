import type { MetadataRoute } from 'next';
import { getSiteUrl } from '@/lib/site-url';

/** The public pages may be found; signed-in pages, private links and the API may not. */
export default function robots(): MetadataRoute.Robots {
  return { rules: { userAgent: '*', allow: '/', disallow: ['/main', '/quiz/', '/api/', '/auth/', '/consent/', '/redirect/'] }, sitemap: `${getSiteUrl()}/sitemap.xml` };
}
