/** The link that brings a friend in: sign-up opens with you filled in as who invited them. The code on Profile holds the same link. */
export function inviteUrl(username: string): string {
  const origin = typeof window !== 'undefined' ? window.location.origin : 'https://academix-web.vercel.app';
  return `${origin}/signup?invite=${encodeURIComponent(username.replace(/^@/, ''))}`;
}

/**
 * Every shared link carries who sent it (owner, 23 Dec 2026), so a friend who signs up from it is theirs
 * (RefCapture on the public pages, sign-up's "Who invited you?"). No username (a guest): the link as is.
 */
export function withRef(url: string, username?: string | null): string {
  const u = username?.replace(/^@/, '').trim();
  if (!u) return url;
  const sep = url.includes('?') ? '&' : '?';
  return `${url}${sep}ref=${encodeURIComponent(u)}`;
}
