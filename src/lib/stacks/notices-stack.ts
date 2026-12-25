import { useCallback, useRef, useState } from 'react';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import type { Notice, NoticePage } from '@/lib/notices/notice-rules';

/**
 * Notifications (ACADEMIX_PLAN Part X, row 4; _launch_02): the page's list and the bell's count, one key each.
 * Until the server has them the list is simply empty and the bell quiet ('PGRST202' = no such function yet).
 */
const SCOPE = 'secondary_flow';
const missing = (e: { code?: string } | null) => e?.code === 'PGRST202';

export function useUnread() {
  const [count, demand, set] = useDemandState<number>(0, { key: 'notices-unread', scope: SCOPE });
  const read = useCallback(async () => {
    const { data, error } = await supabaseBrowser.rpc('notification_unread');
    return error ? null : Number(data ?? 0);
  }, []);
  const load = useCallback(() => { demand(async ({ set: put }) => { const n = await read(); if (n !== null) put(n); }); }, [demand, read]);
  const reload = useCallback(async () => { const n = await read(); if (n !== null) set(n); }, [read, set]);
  return { count: count ?? 0, load, reload, set };
}

export type Notices = { status: 'loading' | 'ready' | 'error'; items: Notice[]; next: NoticePage['next'] };
const EMPTY: Notices = { status: 'loading', items: [], next: null };

export function useNotices(lang: string) {
  const [notices, demand, set] = useDemandState<Notices>(EMPTY, { key: 'notices', scope: SCOPE, deps: [lang] });
  const [more, setMore] = useState<'idle' | 'loading' | 'failed'>('idle');
  const busy = useRef(false);

  const page = useCallback(async (after: NoticePage['next']): Promise<NoticePage | null> => {
    try {
      const { data, error } = await supabaseBrowser.rpc('notification_list', { p_locale: lang, p_after: after, p_limit: 30 });
      if (error) return missing(error) ? { items: [], next: null } : null;
      return { items: (data?.items ?? []) as Notice[], next: data?.next ?? null };
    } catch { return null; }
  }, [lang]);

  /** What is on screen stays while it is read again; an error only shows when there is nothing. */
  const load = useCallback(() => {
    demand(async ({ get, set: put }) => {
      const first = await page(null);
      if (first) put({ status: 'ready', ...first });
      else if (!get()?.items.length) put({ status: 'error', items: [], next: null });
    });
  }, [demand, page]);
  const reload = useCallback(() => { StateStack.core.resetDemand(SCOPE, 'notices'); load(); }, [load]);
  const retry = useCallback(() => { set(EMPTY); reload(); }, [set, reload]);

  const loadMore = useCallback(async () => {
    if (busy.current || !notices.next) return;
    busy.current = true; setMore('loading');
    const got = await page(notices.next);
    busy.current = false; setMore(got ? 'idle' : 'failed');
    if (got) set((s) => { const seen = new Set(s.items.map((i) => i.id)); return { ...s, items: [...s.items, ...got.items.filter((i) => !seen.has(i.id))], next: got.next }; });
  }, [notices.next, page, set]);

  return { notices, more, load, reload, retry, loadMore };
}

/** The page has been seen: everything up to its newest row. Returns what is still unread, or null. */
export async function markNoticesRead(upTo: string): Promise<number | null> {
  const { data, error } = await supabaseBrowser.rpc('notification_read', { p_up_to: upTo });
  return error ? null : Number(data ?? 0);
}
