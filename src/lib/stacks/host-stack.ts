import { useCallback, useEffect } from 'react';
import { useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { useDemandState, StateStack } from '@academix-admin/state-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import type { SealKind } from '@/components/Seal/Seal';
import { keepHeld } from './effects';

export type HostTopic = { topics_id: string; topics_identity: string; topics_image: string | null; questions: number; practice: number };
export type Host = {
  status: string; you: boolean; seal?: SealKind; followers: number; you_follow: boolean; approved_questions: number; plays: number;
  host: { users_id: string; users_names?: string; users_username?: string; users_image?: string | null } | null;
  topics: HostTopic[]; badges: string[];
};
const SCOPE = 'secondary_flow';

/** Someone's public record (`host_page`): their page shows all of it, Profile the seal and the figures of your own. Read again when the page is back in front. */
export function useHost(hostId: string | undefined, lang: string) {
  const nav = useNav();
  const key = `host-page:${hostId ?? ''}`;
  const [host, demand] = useDemandState<Host | 'failed' | null>(null, { key, scope: SCOPE, deps: [lang] });
  const load = useCallback(() => {
    if (!hostId) return;
    demand(async ({ get, set }) => {
      const { data, error } = await supabaseBrowser.rpc('host_page', { p_locale: lang, p_host_id: hostId });
      if (error) { set(keepHeld(get())); return; }
      set(data?.status === 'Host.ok' ? (data as Host) : 'failed');
    });
  }, [demand, lang, hostId]);
  const reload = useCallback(() => { StateStack.core.resetDemand(SCOPE, key); load(); }, [load, key]);
  useEffect(load, [load]);
  usePageLifecycle(nav, { onResume: reload }, [reload]);
  return { host, reload };
}
