import { useCallback, useEffect, useRef, useState } from 'react';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { patchHeld } from '@/lib/stacks/effects';
import { helpService, pictureUrl, type Account, type DeskState, type TeamRow } from '@/lib/help/help-service';
import { mergeTalk, nextPage, olderTalk, type DeskRow, type HelpMe, type HelpPublic, type Kind, type Line, type Page, type Talk, type TalkRow } from '@/lib/help/help-rules';

const SCOPE = 'secondary_flow';
const memory = (key: string) => ({ key, scope: SCOPE, persist: false, deps: [key] });

/** Reads now, and again each time `reload` is called; what is held stays on screen meanwhile. */
function useRead(key: string, load: () => void) {
  useEffect(() => { load(); }, [load]);
  return useCallback(() => { StateStack.core.resetDemand(SCOPE, key); load(); }, [key, load]);
}

/** "Something new" from the server, with nothing in it: the page reads again, with its own right to read. A lost line is said, and read again when it is back. */
export function useNudge(topic: string | null | undefined, onNew: () => void): boolean {
  const [up, setUp] = useState(true), heard = useRef(onNew);
  heard.current = onNew;
  useEffect(() => {
    if (!topic) return;
    let was = true;
    const channel = supabaseBrowser.channel(topic).on('broadcast', { event: 'new' }, () => heard.current()).subscribe((s) => {
      const now = s === 'SUBSCRIBED';
      setUp(now);
      if (now && !was) heard.current();
      was = now;
    });
    return () => { void supabaseBrowser.removeChannel(channel); };
  }, [topic]);
  return up;
}

export function useHelpPublic(lang: string, first: HelpPublic | null = null) {
  const key = `help-public:${lang}`;
  const [state, demand] = useDemandState<{ data: HelpPublic | null; failed: boolean }>({ data: first, failed: false }, memory(key));
  const load = useCallback(() => { demand(async ({ get, set }) => { const data = await helpService.everyone(lang); set(data ? { data, failed: false } : { data: get().data, failed: !get().data }); }); }, [demand, lang]);
  const reload = useRead(key, load);
  return { data: state.data ?? first, failed: state.failed, reload };
}

export function useHelpMe(me: string | undefined) {
  const key = `help-me:${me ?? ''}`;
  const [state, demand, set] = useDemandState<HelpMe | null>(null, memory(key));
  const load = useCallback(() => { if (me) demand(async ({ get, set: put }) => { put((await helpService.me()) ?? get()); }); }, [demand, me]);
  const reload = useRead(key, load);
  const duty = useCallback(async (on: boolean) => {
    set((s) => s && { ...s, duty: on });
    const r = await helpService.duty(on);
    if (r.status !== 'Tell.ok') set((s) => s && { ...s, duty: !on });
    return r.status;
  }, [set]);
  return { me: state, reload, duty };
}

type Mine = { page: Page<TalkRow> | null; failed: boolean };
export function useTalks(me: string) {
  const key = `help-talks:${me}`;
  const [state, demand, set] = useDemandState<Mine>({ page: null, failed: false }, memory(key)), [more, setMore] = useState(false);
  const load = useCallback(() => { if (me) demand(async ({ get, set: put }) => { const page = await helpService.mine(null); put(page ? { page, failed: false } : { page: get().page, failed: !get().page }); }); }, [demand, me]);
  const reload = useRead(key, load);
  const loadMore = useCallback(async () => {
    const after = state.page?.next;
    if (!after || more) return;
    setMore(true);
    const page = await helpService.mine(after);
    setMore(false);
    if (page) set((s) => (s.page ? { ...s, page: nextPage(s.page, page) } : s));
  }, [state.page?.next, more, set]);
  return { ...state, more, reload, loadMore };
}

/** A change to one message shows in every list that holds it, at once (effects.ts); the lists read again when they are next shown. */
function paintTalk(id: string, x: { last?: Line; state?: Talk['state']; new?: boolean }) {
  const row = <T extends TalkRow>(r: T): T => (r.id === id ? { ...r, ...x, at: x.last?.at ?? r.at } : r);
  patchHeld<Mine>(/^help-talks:/, (s) => (s?.page ? { ...s, page: { ...s.page, items: s.page.items.map(row) } } : s));
  patchHeld<HelpMe | null>(/^help-me:/, (s) => (s?.last?.id === id ? { ...s, new: x.new === false && s.last.new ? Math.max(0, s.new - 1) : s.new, last: row(s.last) } : s));
}
/** A message just written is there when its page opens, before the server has been asked for it. */
export function openedTalk(id: string, no: number, kind: Kind, body: string, picture: string | null, me: string) {
  const at = new Date().toISOString(), last: Line = { id: -1, team: false, body, picture, at, name: null, going: 'sent' }, row: TalkRow = { id, no, kind, state: 'open', at, new: false, last };
  patchHeld<Mine>(`help-talks:${me}`, (s) => (s?.page ? { ...s, page: { ...s.page, items: [row, ...s.page.items.filter((r) => r.id !== id)] } } : s));
  patchHeld<HelpMe | null>(`help-me:${me}`, (s) => s && { ...s, last: row });
}

type Held = { talk: Talk | null; status: 'loading' | 'ready' | 'gone' | 'failed' };
let written = 0;
/** One message, live. What is written shows at once, says when it did not go, and can be sent again. `agent`: it is answered, not asked. */
export function useTalk(id: string, agent: boolean) {
  const key = `help-talk:${agent ? 'team' : 'me'}:${id}`;
  const [state, demand, set] = useDemandState<Held>({ talk: null, status: 'loading' }, memory(key)), [older, setOlder] = useState(false);
  const load = useCallback(() => {
    if (id) demand(async ({ get, set: put }) => {
      const { talk, gone } = await helpService.talk(id), held = get().talk;
      put(talk ? { talk: mergeTalk(held, talk), status: 'ready' } : { talk: held, status: gone ? 'gone' : held ? 'ready' : 'failed' });
      const last = talk?.lines[talk.lines.length - 1];
      if (talk?.mine && last) paintTalk(id, { last, state: talk.state, new: false });
    });
  }, [demand, id]);
  const reload = useRead(key, load);
  const live = useNudge(id ? `tell:${id}` : null, reload);
  const line = useCallback((n: number, change: (l: Line) => Line | null) => set((s) => ({ ...s, talk: s.talk && { ...s.talk, lines: s.talk.lines.flatMap((l) => (l.id === n ? change(l) ?? [] : l)) } })), [set]);
  const go = useCallback(async (l: Line, done = false) => {
    line(l.id, (x) => ({ ...x, going: 'sending' }));
    const r = agent ? await helpService.answer(id, l.body, { picture: l.picture, note: l.note, done }) : await helpService.more(id, l.body, l.picture), ok = r.status === (agent ? 'Tell.ok' : 'Tell.sent');
    line(l.id, (x) => ({ ...x, going: ok ? 'sent' : 'failed' }));
    if (ok) { if (!l.note) { const now = agent ? (done ? 'done' : 'asked') : 'open'; set((s) => ({ ...s, talk: s.talk && { ...s.talk, state: now } })); paintTalk(id, { last: l, state: now }); } reload(); }
    return r.status;
  }, [agent, id, line, reload, set]);
  const send = useCallback((body: string, picture: string | null, x: { note?: boolean; done?: boolean } = {}) => {
    const l: Line = { id: -(++written), team: agent, note: x.note, body, picture, at: new Date().toISOString(), name: null, going: 'sending' };
    set((s) => ({ ...s, talk: s.talk && { ...s.talk, lines: [...s.talk.lines, l] } }));
    return go(l, x.done);
  }, [agent, go, set]);
  const act = useCallback(async (call: () => Promise<{ status: string }>, change: (t: Talk) => Talk) => {
    const r = await call();
    if (r.status === 'Tell.ok') { set((s) => ({ ...s, talk: s.talk && change(s.talk) })); reload(); }
    return r.status;
  }, [reload, set]);
  const loadOlder = useCallback(async () => {
    const first = state.talk?.lines.find((l) => !l.going)?.id;
    if (!first || older) return;
    setOlder(true);
    const { talk } = await helpService.talk(id, first);
    setOlder(false);
    if (talk) set((s) => ({ ...s, talk: s.talk && olderTalk(s.talk, talk) }));
  }, [id, older, set, state.talk]);
  return {
    ...state, live, older, loadOlder, reload, send, again: go, drop: (n: number) => line(n, () => null),
    settle: () => act(() => (agent ? helpService.answer(id, '', { done: true }) : helpService.sorted(id)), (t) => ({ ...t, state: 'done' })).then((s) => { if (s === 'Tell.ok') paintTalk(id, { state: 'done' }); return s; }),
    rate: (stars: number) => act(() => helpService.sorted(id, stars), (t) => ({ ...t, stars })),
    take: (on: boolean, to: string | null = null) => act(() => helpService.take(id, on, to), (t) => (on && !to ? t : { ...t, agent: null })),
  };
}

type DeskHeld = { page: Page<DeskRow> | null; waiting: number; mine: number; live: string | null; status: 'loading' | 'ready' | 'denied' | 'failed' };
export function useDesk(which: DeskState, find: string) {
  const key = `help-desk:${which}:${find}`;
  const [state, demand, set] = useDemandState<DeskHeld>({ page: null, waiting: 0, mine: 0, live: null, status: 'loading' }, memory(key)), busy = useRef(false), [more, setMore] = useState(false);
  const load = useCallback(() => {
    demand(async ({ get, set: put }) => {
      const { page, denied } = await helpService.desk(which, null, find);
      put(denied ? { page: null, waiting: 0, mine: 0, live: null, status: 'denied' } : page ? { page, waiting: page.waiting, mine: page.mine, live: page.live, status: 'ready' } : { ...get(), status: get().page ? 'ready' : 'failed' });
    });
  }, [demand, which, find]);
  const reload = useRead(key, load);
  const live = useNudge(state.live, reload);
  const loadMore = useCallback(async () => {
    const after = state.page?.next;
    if (!after || busy.current) return;
    busy.current = true; setMore(true);
    const { page } = await helpService.desk(which, after, find);
    busy.current = false; setMore(false);
    if (page) set((s) => (s.page ? { ...s, page: nextPage(s.page, page) } : s));
  }, [state.page?.next, which, find, set]);
  return { ...state, up: live, more, reload, loadMore };
}

/** The account behind a message, asked for by a tap (each look is written down) and forgotten when the talk is left. */
export function useAccount(id: string) {
  const key = `help-account:${id}`;
  const [state, demand] = useDemandState<{ data: Account | null; failed: boolean; asked: boolean }>({ data: null, failed: false, asked: false }, memory(key));
  const look = useCallback(() => { StateStack.core.resetDemand(SCOPE, key); demand(async ({ set }) => { set({ data: null, failed: false, asked: true }); const data = await helpService.account(id); set(data?.status === 'Tell.ok' ? { data, failed: false, asked: true } : { data: null, failed: true, asked: true }); }); }, [demand, id, key]);
  return { ...state, look };
}

type Team = { items: TeamRow[] | null; admin: boolean; status: 'loading' | 'ready' | 'failed' };
export function useTeam(on = true) {
  const key = 'help-team';
  const [state, demand, set] = useDemandState<Team>({ items: null, admin: false, status: 'loading' }, memory(key));
  const load = useCallback(() => { if (on) demand(async ({ get, set: put }) => { const r = await helpService.team(); put(r?.items ? { items: r.items, admin: r.admin, status: 'ready' } : { ...get(), status: get().items ? 'ready' : 'failed' }); }); }, [demand, on]);
  const reload = useRead(key, load);
  const save = useCallback(async (username: string, name: string | null, active: boolean) => {
    const r = await helpService.saveAgent(username, name, active);
    if (r.status === 'Tell.ok') { if (!active) set((s) => ({ ...s, items: s.items?.filter((a) => a.username !== username) ?? null })); reload(); }
    return r.status;
  }, [reload, set]);
  return { ...state, reload, save };
}

/** A private picture's address. */
export function useHelpPicture(name: string | null): string | null | undefined {
  const [url, demand] = useDemandState<string | null | undefined>(undefined, { ...memory(`help-picture:${name ?? ''}`), ttl: 3000 });
  useEffect(() => { if (name) demand(async ({ set }) => { set(await pictureUrl(name)); }); }, [demand, name]);
  return url;
}
