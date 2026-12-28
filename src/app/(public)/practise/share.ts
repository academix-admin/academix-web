import { getSiteUrl } from '@/lib/site-url';
import { withRef } from '@/lib/share/share-link';

/**
 * Send a free-practice link (5.4g item 8): the phone's share sheet where there is one, otherwise the
 * link is copied. Returns what happened, so the caller can say "Link copied".
 */
export async function shareLink(path: string, text: string, username?: string | null): Promise<'shared' | 'copied' | 'failed'> {
  // Owner, 23 Dec: every shared link carries who sent it.
  const url = withRef(`${getSiteUrl()}${path}`, username);
  if (typeof navigator.share === 'function') {
    try {
      await navigator.share({ text, url });
      return 'shared';
    } catch (e) {
      if ((e as DOMException)?.name === 'AbortError') return 'failed';
    }
  }
  try {
    await navigator.clipboard.writeText(`${text} ${url}`);
    return 'copied';
  } catch {
    return 'failed';
  }
}
