import { useCallback, useEffect, useRef } from 'react';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { isUnused } from '@/lib/devices/device-words';

/**
 * Where the account is open (Workstream G2; pages since 28 Dec 2026, `my_devices` in _devices_01): this device, how many places in all, and
 * the others 20 at a time. Not persisted: session ids and IP addresses stay in memory only. A log-out shows at once and is put back if the
 * server says no. Where each place is comes after the list, and only for the rows that are here.
 */
export interface Device { id: string; user_agent: string | null; ip: string | null; device_name: string | null; platform: string | null; used_at: string }
export type DevicePlace = { city: string; region: string; country: string; country_code: string };
export type DevicesState = {
  here: Device | null; total: number; unused: number;
  /** The other places read so far. null: nothing has been read yet. */
  others: Device[] | null; more: boolean;
  places: Record<string, DevicePlace>; failed: boolean;
};
type Page = { status: string; here: Device | null; total: number; unused: number; devices: Device[]; more: boolean };

const KEY = 'device-sessions', SCOPE = 'secondary_flow';
const initial: DevicesState = { here: null, total: 0, unused: 0, others: null, more: false, places: {}, failed: false };

async function readPage(after?: Device): Promise<Page | null> {
  const { data, error } = await supabaseBrowser.rpc('my_devices', after ? { p_after: { at: after.used_at, id: after.id } } : {});
  return error || (data as Page | null)?.status !== 'Devices.ok' ? null : (data as Page);
}

async function readPlaces(list: (Device | null)[], known: Record<string, DevicePlace>): Promise<Record<string, DevicePlace>> {
  const ips = [...new Set(list.map((s) => s?.ip).filter((ip): ip is string => !!ip && !known[ip]))];
  if (!ips.length) return {};
  try {
    const { data } = await supabaseBrowser.auth.getSession();
    const res = await fetch('/api/geo', { method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${data.session?.access_token}` }, body: JSON.stringify({ ips }) });
    return (await res.json().catch(() => ({})))?.locations ?? {};
  } catch { return {}; }
}

export function useDeviceSessions() {
  const [state, demand, set] = useDemandState<DevicesState>(initial, { key: KEY, scope: SCOPE, persist: false });

  const load = useCallback(() => {
    demand(async ({ get, set: put }) => {
      const page = await readPage();
      if (!page) { put({ ...get(), failed: true }); return; }
      put({ ...get(), here: page.here, total: page.total, unused: page.unused, others: page.devices, more: page.more, failed: false }, { override: true });
      const places = await readPlaces([page.here, ...page.devices], get().places);
      if (Object.keys(places).length) put({ ...get(), places: { ...get().places, ...places } });
    });
  }, [demand]);
  useEffect(() => { load(); }, [load]);
  const reload = useCallback(async () => { StateStack.core.resetDemand(SCOPE, KEY); load(); }, [load]);

  const held = useRef(state), asking = useRef(false);
  held.current = state;
  /** The next 20. false: they could not be read. */
  const more = useCallback(async (): Promise<boolean> => {
    const { others, more: has, places: known } = held.current;
    if (!has || !others?.length || asking.current) return true;
    asking.current = true;
    const page = await readPage(others[others.length - 1]);
    asking.current = false;
    if (!page) return false;
    set((p) => ({ ...p, others: [...(p.others ?? []), ...page.devices.filter((d) => !p.others?.some((x) => x.id === d.id))], more: page.more }));
    const places = await readPlaces(page.devices, known);
    if (Object.keys(places).length) set((p) => ({ ...p, places: { ...p.places, ...places } }));
    return true;
  }, [set]);

  /** Shown at once; put back when the server says no. `undo` when only a part should come back: another log-out may be on its way. */
  const now = useCallback(async (next: (s: DevicesState) => DevicesState, send: () => PromiseLike<{ error: unknown }>, undo?: (s: DevicesState) => DevicesState): Promise<boolean> => {
    const before = held.current;
    set(next);
    const { error } = await send();
    if (error) set(undo ?? ((p) => ({ ...before, places: p.places })));
    return !error;
  }, [set]);
  const onlyThis = (s: DevicesState): DevicesState => ({ ...s, others: [], more: false, total: s.here ? 1 : 0, unused: 0 });

  /** Log out one other place; its refresh tokens go with it. */
  const endOne = useCallback((d: Device) => {
    const old = isUnused(d.used_at) ? 1 : 0;
    return now(
      (s) => ({ ...s, others: s.others?.filter((x) => x.id !== d.id) ?? null, total: s.total - 1, unused: s.unused - old }),
      () => supabaseBrowser.rpc('revoke_my_session', { p_session_id: d.id }),
      (s) => ({ ...s, others: [...(s.others ?? []), d].sort((a, b) => (a.used_at < b.used_at ? 1 : -1)), total: s.total + 1, unused: s.unused + old }));
  }, [now]);
  /** Every place not used for a month. */
  const endUnused = useCallback(() => now(
    (s) => ({ ...s, others: s.others?.filter((d) => !isUnused(d.used_at)) ?? null, total: s.total - s.unused, unused: 0 }),
    () => supabaseBrowser.rpc('end_unused_devices')), [now]);
  /** Every place but this one. */
  const endOthers = useCallback(() => now(onlyThis, () => supabaseBrowser.auth.signOut({ scope: 'others' })), [now]);
  /** The server just signed out everywhere else by itself (a new password). The code made a new sign-in, so the rest is read again. */
  const onlyHere = useCallback(() => { set(onlyThis); void reload(); }, [set, reload]);

  return { state, reload, more, endOne, endUnused, endOthers, onlyHere };
}
