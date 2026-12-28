import { supabaseBrowser } from '@/lib/supabase/client';
import { placeOf } from '@/lib/report-error';
import { publicList } from '@/lib/public-lists';
import { PictureError, readPicture, shapePicture, WHOLE } from '@/lib/pictures';
import type { After, DeskRow, HelpMe, HelpPublic, Kind, Page, Payment, Talk, TalkRow } from './help-rules';

/** The server's calls for the help centre. `status` is the server's own word, 'offline' when nothing came back, 'failed' for the rest. */
export type Said = { status: string; id?: string; no?: number };
export type DeskState = 'open' | 'mine' | 'done';
export type Desk = Page<DeskRow> & { status: string; waiting: number; mine: number; live: string };
export type Account = {
  status: string; name: string; username: string; image: string | null; verified: boolean; joined: string; email: string; phone: string | null; country: Record<string, string> | null; role: Record<string, string> | null;
  told: number; balance: number | null; payments: Payment[];
};
export type TeamRow = { id: string; name: string; username: string; image: string | null; on: boolean; me: boolean; settled?: number; holds?: number; stars?: number | null };

async function call<T>(fn: string, args: Record<string, unknown> = {}): Promise<{ data: T | null; status: string }> {
  try {
    const { data, error, status } = await supabaseBrowser.rpc(fn, args);
    if (error) return { data: null, status: status ? 'failed' : 'offline' };
    return { data: data as T, status: String((data as { status?: string } | null)?.status ?? 'Tell.ok') };
  } catch { return { data: null, status: 'offline' }; }
}
const said = async (fn: string, args: Record<string, unknown>): Promise<Said> => { const r = await call<Said>(fn, args); return { ...r.data, status: r.status }; };

export const helpService = {
  everyone: async (lang: string) => (await publicList<HelpPublic>('help', { l: lang })).data,
  me: async () => (await call<HelpMe>('help_me')).data,
  write: (m: { kind: Kind; body: string; place: string; about?: string | null; email?: string; lang: string; picture?: string | null }) => said('tell_us', {
    p_kind: m.kind, p_body: m.body, p_place: placeOf(m.place), p_about: m.about ?? null, p_email: m.email?.trim() || null, p_locale: m.lang, p_picture: m.picture ?? null,
    p_app: `web ${(process.env.NEXT_PUBLIC_VERCEL_GIT_COMMIT_SHA ?? '').slice(0, 8)}`.trim(), p_device: navigator.userAgent.slice(0, 200),
  }),
  mine: async (after: After) => (await call<Page<TalkRow>>('tell_us_mine', { p_after: after })).data,
  talk: async (id: string, before: number | null = null) => { const r = await call<Talk>('tell_thread', { p_tell: id, p_before: before }); return { talk: r.status === 'Tell.ok' ? r.data : null, gone: r.status === 'Tell.not_found' }; },
  more: (id: string, body: string, picture: string | null) => said('tell_us_more', { p_tell: id, p_body: body, p_picture: picture }),
  sorted: (id: string, stars: number | null = null) => said('tell_us_sorted', { p_tell: id, p_stars: stars }),
  // The team
  desk: async (state: DeskState, after: After, find: string) => { const r = await call<Desk>('tell_desk', { p_state: state, p_after: after, p_find: find || null }); return { page: r.status === 'Tell.ok' ? r.data : null, denied: r.status === 'Tell.not_allowed' }; },
  take: (id: string, on: boolean, to: string | null = null) => said('tell_take', { p_tell: id, p_on: on, p_to: to }),
  answer: (id: string, body: string, x: { done?: boolean; picture?: string | null; note?: boolean } = {}) => said('tell_answer', { p_tell: id, p_body: body, p_done: !!x.done, p_picture: x.picture ?? null, p_note: !!x.note }),
  account: async (id: string) => (await call<Account>('help_person', { p_tell: id })).data,
  duty: (on: boolean | null = null) => said('help_duty', { p_on: on }),
  team: async () => (await call<{ status: string; admin: boolean; items: TeamRow[] }>('help_agents')).data,
  saveAgent: (username: string, name: string | null, active: boolean) => said('help_agent_save', { p_username: username, p_name: name, p_active: active }),
  sayTrouble: (level: 'slow' | 'down', en: string, fr: string) => said('help_status_save', { p_level: level, p_en: en, p_fr: fr }),
  endTrouble: (id: number) => said('help_status_save', { p_level: null, p_id: id }),
};

/** A receipt or a screenshot: made small, put in the person's own folder of the private store. Answers its name there. */
export async function sendPicture(usersId: string, file: File): Promise<string> {
  const p = await readPicture(file);
  try {
    const name = `${usersId}/${crypto.randomUUID()}.jpg`;
    const { error } = await supabaseBrowser.storage.from('help').upload(name, await shapePicture(p, p.width / p.height, WHOLE, Math.min(1600, p.width)), { contentType: 'image/jpeg' });
    if (error) throw new PictureError('pic_failed');
    return name;
  } finally { p.close(); }
}
/** Its address, good for an hour, only for who may see it. */
export async function pictureUrl(name: string): Promise<string | null> {
  try { return (await supabaseBrowser.storage.from('help').createSignedUrl(name, 3600)).data?.signedUrl ?? null; } catch { return null; }
}
