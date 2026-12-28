/** Missions and medals (_missions_01_goals): the server says what is on, how far a person is and what they collected. */
export type GoalKind = 'start' | 'day' | 'week' | 'badge';
export type Goal = { key: string; kind: GoalKind; steps: number[]; stars: number[]; go: string; have: number; reached: number; got: number; picture: string; secret: boolean; title: string | null; line: string | null };
export type Goals = { stars: number; dayEnds: string; weekEnds: string; goals: Goal[] };

const KINDS = ['start', 'day', 'week', 'badge'], nums = (x: unknown): number[] | null => (Array.isArray(x) && x.length > 0 && x.every((n) => typeof n === 'number') ? x : null);
const words = (x: unknown) => (typeof x === 'string' ? x : null);

/** The server's words as our shape. A goal this version cannot read is left out, so a new kind never breaks an old page. */
export function readGoals(x: unknown): Goals | null {
  const o = x as Record<string, unknown> | null;
  if (!o || o.status !== 'Goals.ok' || !Array.isArray(o.goals)) return null;
  const goals = o.goals.flatMap((g: Record<string, unknown>): Goal[] => {
    const steps = nums(g?.steps), stars = nums(g?.stars);
    if (typeof g?.key !== 'string' || !KINDS.includes(String(g.kind)) || !steps || !stars || steps.length !== stars.length) return [];
    return [{ key: g.key, kind: g.kind as GoalKind, steps, stars, go: words(g.go) ?? '', have: Number(g.have) || 0, reached: Math.min(Number(g.reached) || 0, steps.length), got: Math.min(Number(g.got) || 0, steps.length), picture: words(g.picture) ?? '', secret: g.secret === true, title: words(g.title), line: words(g.line) }];
  });
  return { stars: Number(o.stars) || 0, dayEnds: String(o.day_ends), weekEnds: String(o.week_ends), goals };
}
export const isReady = (g: Goal) => g.reached > g.got;
export const isDone = (g: Goal) => g.got >= g.steps.length;
/** Stars waiting on one goal. */
export const waiting = (g: Goal) => g.stars.slice(g.got, g.reached).reduce((a, b) => a + b, 0);
/** What to reach next, or the last one when all are reached. */
export const nextStep = (g: Goal) => g.steps[Math.min(g.reached, g.steps.length - 1)];
/** How full the ring is, 0 to 1. */
export const fullness = (g: Goal) => (g.reached >= g.steps.length ? 1 : Math.max(0, Math.min(1, g.have / nextStep(g))));
/** Taken at once, before the server has answered: one goal, or everything waiting. */
export function collected(s: Goals, key?: string): Goals {
  let add = 0;
  const goals = s.goals.map((g) => (isReady(g) && (!key || g.key === key) ? ((add += waiting(g)), { ...g, got: g.reached }) : g));
  return add ? { ...s, stars: s.stars + add, goals } : s;
}
/** First steps leave the page when the last is collected; those still to do come first. A finished day stays until midnight, so the day shows what it was. */
export const ofKind = (s: Goals, kind: GoalKind) => { const list = s.goals.filter((g) => g.kind === kind); return kind !== 'start' ? list : list.every(isDone) ? [] : [...list].sort((a, b) => Number(isDone(a)) - Number(isDone(b))); };
/** The medals worth showing first: ready to collect, then the nearest to the next one. Secrets wait at the end. */
export const nearest = (list: Goal[]) => [...list].sort((a, b) => Number(isReady(b)) - Number(isReady(a)) || Number(isDone(a)) - Number(isDone(b)) || Number(a.secret) - Number(b.secret) || fullness(b) - fullness(a));
/** Whole hours, or minutes in the last hour; a minute at the least. */
export function left(until: string, now: number): { n: number; unit: 'day' | 'hour' | 'minute' } {
  const m = Math.max(1, Math.ceil((Date.parse(until) - now) / 60_000));
  return m >= 2880 ? { n: Math.floor(m / 1440), unit: 'day' } : m >= 60 ? { n: Math.floor(m / 60), unit: 'hour' } : { n: m, unit: 'minute' };
}
