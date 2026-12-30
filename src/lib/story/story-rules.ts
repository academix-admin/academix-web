import data from './stories.json';

/**
 * Stories you steer (owner, 30 Dec 2026: "you pick which and it decides the next until you get to the end"). A story is scenes; each has
 * people standing somewhere, one line, and what you may do next, until a scene that is an ending. `stories.json` holds them all, in English
 * and French; the app reads the same file from /api/stories, so a new story needs no new app. The people and places are drawings in
 * public/story, the same cast as our reels. `story-rules.test.ts` proves every choice leads somewhere and every scene can be reached.
 */
export type Words = { en: string; fr: string };
export type Pick = Words & { to: string; mark?: 'right' | 'wrong' };
export type Scene = { at: string; who: string[]; by?: string; say: Words; picks?: Pick[]; end?: Words };
export type Story = { id: string; cover: string; people: string[]; title: Words; line: Words; start: string; scenes: Record<string, Scene> };

export const STORIES = data.stories as unknown as Story[];
export const NAMES = data.names as Record<string, Words>;
export const said = (w: Words, lang: string) => (lang === 'fr' ? w.fr : w.en);
export const storyOf = (id: string) => STORIES.find((s) => s.id === id) ?? null;
export const endingsOf = (s: Story) => Object.keys(s.scenes).filter((k) => s.scenes[k].end);
export const endingOf = (s: Story | null, id: string | null | undefined) => (s && id && Object.hasOwn(s.scenes, id) ? s.scenes[id].end ?? null : null);
export const art = (name: string) => `/story/${name}.svg`;

/** Every drawing the next tap could need, so no scene opens empty. */
export const nextArt = (s: Story, at: string) => [...new Set((s.scenes[at].picks ?? []).flatMap((p) => { const n = s.scenes[p.to]; return [n.at, ...n.who]; }))].map(art);
/** Back to the last place there was something to decide; null when nothing was decided yet. */
export function lastChoice(s: Story, path: string[]): string[] | null {
  for (let i = path.length - 2; i >= 0; i--) if ((s.scenes[path[i]].picks?.length ?? 0) > 1) return path.slice(0, i + 1);
  return null;
}
/** "7 in 100 end here". Not said until enough people have finished for it to mean something. */
export const RARE_FROM = 30;
export const rarity = (n: number, all: number) => (all < RARE_FROM ? null : Math.max(1, Math.round((n / all) * 100)));

const KEY = 'ax:stories';
type Found = Record<string, string[]>;
/** The endings this device has found. */
export const storyDevice = {
  read(): Found { try { const v = JSON.parse(localStorage.getItem(KEY) ?? '{}'); return v && typeof v === 'object' && !Array.isArray(v) ? v : {}; } catch { return {}; } },
  /** True when it is a new one. */
  add(story: string, ending: string): boolean {
    const f = storyDevice.read(), had = f[story] ?? [];
    if (had.includes(ending)) return false;
    try { localStorage.setItem(KEY, JSON.stringify({ ...f, [story]: [...had, ending] })); } catch { /* storage off: it is still counted on screen */ }
    return true;
  },
};
