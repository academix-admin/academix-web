/**
 * Send a free-practice link (5.4g item 8): the phone's share sheet where there is one, otherwise the
 * link is copied. Returns what happened, so the caller can say "Link copied".
 */
export async function shareLink(path: string, text: string): Promise<'shared' | 'copied' | 'failed'> {
  const url = `${window.location.origin}${path}`;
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
