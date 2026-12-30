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

/**
 * An action the server refused, as one line to report; null for an ordinary answer (a wrong password, a locked screen, a parent's approval, a quiz
 * that is gone). Every call passes here, so a broken save is known the first time it happens to anybody (owner, 30 Dec 2026).
 */
export function refusalOf(url: string, status: number, body: string): string | null {
  if (status < 400 || status === 401 || status === 423 || /AX_[A-Z]+/.test(body) || url.includes('report_client_error')) return null;
  if (url.includes('/auth/v1/') && status < 500) return null;
  let code = '', message = body;
  try { const b = JSON.parse(body); code = String(b.code ?? b.error_code ?? b.status ?? ''); message = String(b.message ?? b.msg ?? b.error ?? ''); } catch { /* not JSON */ }
  if (code === 'P0001') return null;   // said on purpose by the function
  const name = placeOf(url.replace(/[?#].*$/, '').replace(/^https?:\/\/[^/]+\//, '')).slice(0, 90);
  return `Refused ${status} ${name}: ${[code, message].filter(Boolean).join(' ')}`.slice(0, 300);
}

export function reportRefusal(input: RequestInfo | URL, res: Response): void {
  if (res.status < 400 || typeof window === 'undefined') return;
  const url = typeof input === 'string' ? input : input instanceof URL ? input.href : input.url;
  try { void res.clone().text().then((b) => { const line = refusalOf(url, res.status, b); if (line) reportError(line, 'action'); }).catch(() => {}); } catch { /* already read */ }
}

/** A content service (question, topic, category) that did not save and did not say why in its own reasons: what to tell the person, and one line to us.
 *  Its checker being down comes back as a 200, so no failed request is ever seen. */
export function notSaved(what: string, status: number, body: { status?: string; error?: unknown }): 'blocked' | 'busy' | 'failed' {
  const said = String(body?.status ?? '').split('.').pop();
  if (said === 'blocked') return 'blocked';
  if (status < 400) reportError(`Not saved ${status} ${what}: ${said || 'no answer'} ${typeof body?.error === 'string' ? body.error : ''}`.trim().slice(0, 300), 'action');
  return said === 'failed' || status >= 500 ? 'busy' : 'failed';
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
