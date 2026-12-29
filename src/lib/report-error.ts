/**
 * A failure on someone's screen, sent to our own table (ACADEMIX_PLAN Part X, row 9; _launch_04). No account,
 * no session and no ids go with it: the place is the path with its ids blanked. It can never fail out loud,
 * sends each different failure once a visit, and ten at most.
 */
const sent = new Set<string>();
/** Not ours, or not a fault: a lost connection, a cancelled request, a browser's own notice. */
const NOISE = /ResizeObserver loop|AbortError|aborted|Failed to fetch|Load failed|NetworkError|network error|Script error\.?$|chrome-extension|moz-extension/i;

export const placeOf = (path: string) => path.replace(/[0-9a-f]{8}-[0-9a-f-]{27,}/gi, ':id').replace(/\/(q|play)\/[a-z0-9]{8}/i, '/$1/:code').replace(/\/consent\/[^/]+/, '/consent/:token').slice(0, 200);

export function worthReporting(message: string): boolean {
  if (!message || NOISE.test(message) || sent.has(message) || sent.size >= 10) return false;
  sent.add(message);
  return true;
}

export function reportError(error: unknown, where?: string): void {
  try {
    if (process.env.NODE_ENV !== 'production' || typeof window === 'undefined') return;
    const e = error instanceof Error ? error : new Error(typeof error === 'string' ? error : 'Unknown');
    const message = `${e.name}: ${e.message}`;
    if (!worthReporting(message)) return;
    const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? '';
    void fetch(`${process.env.NEXT_PUBLIC_SUPABASE_URL}/rest/v1/rpc/report_client_error`, {
      method: 'POST', keepalive: true,
      headers: { apikey: key, Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        p_app: 'web', p_version: (process.env.NEXT_PUBLIC_VERCEL_GIT_COMMIT_SHA ?? '').slice(0, 8), p_place: `${where ? `${where} ` : ''}${placeOf(window.location.pathname)}`,
        p_message: message.slice(0, 500), p_stack: (e.stack ?? '').slice(0, 4000), p_device: navigator.userAgent.slice(0, 200),
      }),
    }).catch(() => {});
  } catch { /* reporting is never the problem */ }
}

/** A new version went live while this page was open and its old files are gone: a reload fixes it, once. */
export function reloadIfOutdated(error: unknown): boolean {
  if (!/ChunkLoadError|Loading chunk|dynamically imported module/i.test(String((error as Error)?.name) + String((error as Error)?.message))) return false;
  try {
    if (Date.now() - Number(sessionStorage.getItem('ax-reloaded') ?? 0) < 60_000) return false;
    sessionStorage.setItem('ax-reloaded', String(Date.now()));
  } catch { return false; }
  window.location.reload();
  return true;
}
