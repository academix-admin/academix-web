import { useCallback, useEffect } from 'react';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { supabaseBrowser } from '@/lib/supabase/client';

/**
 * Where the user is signed in (Workstream G2), on state-stack (ACADEMIX_PLAN 5.4b, 21 Dec: this list
 * lived in the component's useState, against the rule that fetched data does not).
 *
 * Not persisted: session ids and IP addresses stay in memory only. `reload` resets the key's demand
 * first, since `demand()` runs a loader once per key (USAGE_PATTERN, state-stack). A reload keeps the
 * list on screen until the answer comes. Places are best-effort and arrive after the list.
 */
export interface DeviceSession {
  id: string;
  user_agent: string | null;
  ip: string | null;
  created_at: string;
  refreshed_at: string | null;
  is_current: boolean;
  device_name: string | null;
  platform: string | null;
}

export type DevicePlace = { city: string; region: string; country: string; country_code: string };

export type DeviceSessionsState = {
  sessions: DeviceSession[] | null;
  places: Record<string, DevicePlace>;
  error: boolean;
  loading: boolean;
};

const KEY = 'device-sessions';
const SCOPE = 'secondary_flow';
const initial: DeviceSessionsState = { sessions: null, places: {}, error: false, loading: true };

async function readPlaces(list: DeviceSession[]): Promise<Record<string, DevicePlace>> {
  const ips = [...new Set(list.map((s) => s.ip).filter((ip): ip is string => !!ip))];
  if (!ips.length) return {};
  try {
    const { data } = await supabaseBrowser.auth.getSession();
    const res = await fetch('/api/geo', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${data.session?.access_token}` },
      body: JSON.stringify({ ips }),
    });
    const json = await res.json().catch(() => ({}));
    return json?.locations ?? {};
  } catch {
    return {};
  }
}

export function useDeviceSessions() {
  const [state, demand, set] = useDemandState<DeviceSessionsState>(initial, { key: KEY, scope: SCOPE, persist: false });

  const load = useCallback(() => {
    demand(async ({ get, set: put }) => {
      put({ ...get(), loading: true });
      const { data, error } = await supabaseBrowser.rpc('get_my_sessions');
      if (error) { put({ ...get(), error: true, loading: false }); return; }
      const list = (data as DeviceSession[]) ?? [];
      put({ ...get(), sessions: list, error: false, loading: false });
      const places = await readPlaces(list);
      if (Object.keys(places).length) put({ ...get(), places: { ...get().places, ...places } });
    });
  }, [demand]);

  useEffect(() => { load(); }, [load]);

  const reload = useCallback(async () => {
    StateStack.core.resetDemand(SCOPE, KEY);
    load();
  }, [load]);

  /** Log out one other device; the server deletes the session and its refresh tokens cascade. */
  const revokeOne = useCallback(async (id: string): Promise<boolean> => {
    const { error } = await supabaseBrowser.rpc('revoke_my_session', { p_session_id: id });
    if (error) return false;
    set((prev) => ({ ...prev, sessions: prev.sessions?.filter((s) => s.id !== id) ?? null }));
    reload();
    return true;
  }, [set, reload]);

  /** Log out every device but this one. */
  const revokeOthers = useCallback(async (): Promise<boolean> => {
    const { error } = await supabaseBrowser.auth.signOut({ scope: 'others' });
    if (error) return false;
    set((prev) => ({ ...prev, sessions: prev.sessions?.filter((s) => s.is_current) ?? null }));
    reload();
    return true;
  }, [set, reload]);

  /** The server just signed out everywhere else by itself (a new password). The code made a new sign-in, so the rest is read again. */
  const onlyHere = useCallback(() => {
    set((prev) => ({ ...prev, sessions: prev.sessions?.filter((s) => s.is_current) ?? null }));
    void reload();
  }, [set, reload]);

  return { state, reload, revokeOne, revokeOthers, onlyHere };
}
