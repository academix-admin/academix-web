/**
 * The website's public address: every shared link, the sitemap and the share pictures.
 *
 * Order: NEXT_PUBLIC_SITE_URL → the browser's own address (previews, localhost) → ours, which is what the server writes into the
 * pages search engines read. With "www": that is the one Vercel serves (28 Dec 2026), and the bare address must lead to it.
 * next.config.ts sends the old address's pages here and keeps the same default.
 */
const OURS = 'https://www.academix4u.com';

export function getSiteUrl(): string {
  const env = process.env.NEXT_PUBLIC_SITE_URL;
  if (env) return env.replace(/\/+$/, '');
  if (typeof window !== 'undefined' && window.location?.origin) return window.location.origin;
  return OURS;
}

/**
 * Absolute URL for the OAuth callback (optionally carrying a post-login `next` path). Always the address the person is on:
 * the sign-in's secret is kept by the browser per address, so coming back to another one would fail.
 */
export function authRedirectUrl(next?: string): string {
  const base = `${typeof window !== 'undefined' ? window.location.origin : getSiteUrl()}/auth/callback`;
  return next ? `${base}?next=${encodeURIComponent(next)}` : base;
}
