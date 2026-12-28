import { supabaseBrowser } from '@/lib/supabase/client';
import { publicList } from '@/lib/public-lists';
import { setWordRules, type WordRule } from './looks';

/**
 * What staff chose on the "Pictures and sounds" page (_pictures_01): a picture for a place, or for a topic's words. Everybody reads the
 * same shared list. It is kept on this device, so a known choice shows at once and the list can fail without anybody noticing: a place
 * with no choice has its own drawing (place-pictures.ts), and words with none are matched as always (looks.ts).
 */
export type Desk = { places: Record<string, string>; words: WordRule[] };
const KEEP = 'ax:pictures', NONE: Desk = { places: {}, words: [] };
let desk = NONE, asked = false;
const listeners = new Set<() => void>();

const put = (d: Desk) => { desk = d; setWordRules(d.words); listeners.forEach((f) => f()); };
const isDesk = (d: unknown): d is Desk => !!d && typeof (d as Desk).places === 'object' && Array.isArray((d as Desk).words);
export function loadDesk() {
  if (asked || typeof window === 'undefined') return;
  asked = true;
  try { const kept = JSON.parse(localStorage.getItem(KEEP) ?? 'null'); if (isDesk(kept)) put(kept); } catch { /* storage off */ }
  void publicList<Desk>('pictures').then(({ data }) => { if (isDesk(data)) { put(data); keep(); } });
}
const keep = () => { try { localStorage.setItem(KEEP, JSON.stringify(desk)); } catch { /* storage off */ } };
export const onDesk = (f: () => void) => { listeners.add(f); return () => { listeners.delete(f); }; };
export const deskNow = () => desk;
export const deskBefore = () => NONE;

export type Kind = 'place' | 'word';
export type Choice = { kind: Kind; key: string; picture: string | null; beat: string | null; by: string; at: string };
export type DeskQuiz = { id: string; title: string; topic: string; scene: string; beat: string };
export type DeskPage = { chosen: Choice[]; topics: string[]; quizzes: DeskQuiz[] };
type Answer<T> = { ok: true; data: T } | { ok: false; denied: boolean };

export const deskService = {
  async read(lang: string): Promise<Answer<DeskPage>> {
    const { data, error } = await supabaseBrowser.rpc('picture_desk', { p_locale: lang });
    return !error && data?.status === 'Pictures.ok' ? { ok: true, data: data as DeskPage } : { ok: false, denied: data?.status === 'Pictures.not_allowed' };
  },
  /** Saved for everybody; this device shows it now, others within minutes. Answers what was there before, for undo. */
  async set(kind: Kind, key: string, picture: string | null, beat: string | null = null): Promise<Answer<{ picture: string | null; beat: string | null }>> {
    const { data, error } = await supabaseBrowser.rpc('picture_desk_set', { p_kind: kind, p_key: key, p_picture: picture, p_beat: beat });
    if (error || data?.status !== 'Pictures.ok') return { ok: false, denied: data?.status === 'Pictures.not_allowed' };
    const k = key.trim().toLowerCase();
    if (kind === 'place') { const { [k]: _, ...places } = desk.places; put({ ...desk, places: picture ? { ...places, [k]: picture } : places }); }
    else put({ ...desk, words: [...desk.words.filter((w) => w.w !== k), ...(picture || beat ? [{ w: k, p: picture, b: beat }] : [])] });
    keep();
    return { ok: true, data: data.was };
  },
};
