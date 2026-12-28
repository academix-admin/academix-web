/**
 * The website's public address: every shared link, the sitemap and the share pictures.
 *
 * Order: NEXT_PUBLIC_SITE_URL (https://academix4u.com, set in Vercel once the domain answers) → the current
 * browser origin (previews, localhost) → a fallback for the server when neither is there.
 *
 * With it set, next.config.ts also sends the old address's pages to the new one.
 */
const PROD_FALLBACK = 'https://academix-web.vercel.app';

export function getSiteUrl(): string {
  const env = process.env.NEXT_PUBLIC_SITE_URL;
  if (env) return env.replace(/\/+$/, '');
  if (typeof window !== 'undefined' && window.location?.origin) return window.location.origin;
  return PROD_FALLBACK;
}

/**
 * Absolute URL for the OAuth callback (optionally carrying a post-login `next` path). Always the address the person is on:
 * the sign-in's secret is kept by the browser per address, so coming back to another one would fail.
 */
export function authRedirectUrl(next?: string): string {
  const base = `${typeof window !== 'undefined' ? window.location.origin : getSiteUrl()}/auth/callback`;
  return next ? `${base}?next=${encodeURIComponent(next)}` : base;
}
