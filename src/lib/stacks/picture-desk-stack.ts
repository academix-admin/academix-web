import { useCallback, useEffect } from 'react';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { deskService, type Choice, type DeskPage, type Kind } from '@/lib/pictures/desk';

type State = { page: DeskPage | null; status: 'loading' | 'ready' | 'denied' | 'failed' };
const SCOPE = 'secondary_flow';

/** The staff page's list and its choice page read the same held copy, so a choice shows on both the moment it is saved. */
export function usePictureDesk(lang: string, me: string) {
  const key = `picture-desk:${lang}`;
  const [state, demand, set] = useDemandState<State>({ page: null, status: 'loading' }, { key, scope: SCOPE, persist: false, deps: [key] });
  const load = useCallback(() => {
    demand(async ({ get, set: put }) => {
      const r = await deskService.read(lang);
      put(r.ok ? { page: r.data, status: 'ready' } : r.denied ? { page: null, status: 'denied' } : { page: get().page, status: get().page ? 'ready' : 'failed' });
    });
  }, [demand, lang]);
  useEffect(() => { load(); }, [load]);
  const reload = useCallback(() => { StateStack.core.resetDemand(SCOPE, key); load(); }, [key, load]);
  const save = useCallback(async (kind: Kind, name: string, picture: string | null, beat: string | null) => {
    const r = await deskService.set(kind, name, picture, beat);
    if (!r.ok) return false;
    const mine: Choice = { kind, key: name.trim().toLowerCase(), picture, beat, by: me, at: new Date().toISOString() };
    set((s) => ({ ...s, page: s.page && { ...s.page, chosen: [mine, ...s.page.chosen.filter((c) => c.kind !== kind || c.key !== mine.key)] } }));
    return true;
  }, [set, me]);
  return { ...state, reload, save };
}
