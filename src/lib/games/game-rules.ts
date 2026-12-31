import data from './games.json';
import { art, said, type Words } from '@/lib/story/story-rules';

/**
 * Quick games (owner, 31 Dec 2026: "a lot of things in different games", and "what we advertise or post is what they can find"). Each of our
 * reels that shows a game opens that very game, on the question it showed (`/games/<id>?q=<question>`). All of them are in `games.json`, in
 * English and French; the app reads the same file from /api/games. They are free, need no account, and pay nothing.
 * In the file the FIRST option is the right one; `play()` mixes them. `game-rules.test.ts` reads every question.
 */
export type Round = { id: string; ask?: Words; clues?: Words[]; options: Words[]; why: Words };
export type Kind = 'clues' | 'grab' | 'bool' | 'pick';
export type Game = { id: string; kind: Kind; at: string; face: string; glad: string; sad: string; title: Words; line: Words; count: number; seconds: number; beat: string; rounds: Round[] };
export type Turn = { round: Round; options: { words: Words; right: boolean }[] };

export const GAMES = data.games as Game[];
export const gameOf = (id: string) => GAMES.find((g) => g.id === id) ?? null;
export { art, said };
/** Points for one right answer: with clues, fewer clues earn more. */
export const CLUE_POINTS = [3, 2, 1];
export const worth = (g: Game, cluesSeen: number) => (g.kind === 'clues' ? CLUE_POINTS[cluesSeen - 1] ?? 0 : 1);
export const fullScore = (g: Game) => g.count * (g.kind === 'clues' ? CLUE_POINTS[0] : 1);

const mix = <T,>(list: T[], rand: () => number) => { const a = [...list]; for (let i = a.length - 1; i > 0; i--) { const j = Math.floor(rand() * (i + 1)); [a[i], a[j]] = [a[j], a[i]]; } return a; };
/** One go: the question asked for first, then ones this device has not had, then the ones it had longest ago. True and False never change places. */
export function play(g: Game, seen: string[] = [], first?: string | null, rand: () => number = Math.random): Turn[] {
  const head = g.rounds.filter((r) => r.id === first), rest = g.rounds.filter((r) => r.id !== first);
  const fresh = mix(rest.filter((r) => !seen.includes(r.id)), rand), old = rest.filter((r) => seen.includes(r.id)).sort((a, b) => seen.indexOf(a.id) - seen.indexOf(b.id));
  return [...head, ...fresh, ...old].slice(0, g.count).map((round) => {
    const options = round.options.map((words, i) => ({ words, right: i === 0 }));
    return { round, options: g.kind === 'bool' ? options.sort((a, b) => (a.words.en === 'True' ? 0 : 1) - (b.words.en === 'True' ? 0 : 1)) : mix(options, rand) };
  });
}
/** The right answer, then why. A reason that begins with the answer goes on from it ("Peru" + " is in South America."), so it is never said twice. */
export function told(turn: Turn, lang: string): [string, string] {
  const answer = said(turn.round.options[0], lang), why = said(turn.round.why, lang), rest = why.slice(answer.length);
  return why.startsWith(answer) && /^[^\p{L}\d]/u.test(rest) ? [answer, rest] : [`${answer}.`, ` ${why}`];
}
/** The game shown large: another one each day, the same for everybody. */
export const todaysGame = (now = Date.now()) => GAMES[Math.floor((now + 36e5) / 864e5) % GAMES.length];

const KEY = 'ax:games';
type Kept = Record<string, { seen: string[]; best: number }>;
export const gameDevice = {
  read(): Kept { try { const v = JSON.parse(localStorage.getItem(KEY) ?? '{}'); return v && typeof v === 'object' && !Array.isArray(v) ? v : {}; } catch { return {}; } },
  /** Keeps what was asked, newest last, and the best score. True when this one is a new best. */
  add(g: Game, asked: string[], score: number): boolean {
    const all = gameDevice.read(), had = all[g.id] ?? { seen: [], best: 0 };
    try { localStorage.setItem(KEY, JSON.stringify({ ...all, [g.id]: { seen: [...had.seen.filter((x) => !asked.includes(x)), ...asked], best: Math.max(had.best, score) } })); } catch { /* storage off */ }
    return score > had.best;
  },
};
