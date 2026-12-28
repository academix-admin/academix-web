import parts from './parts.json';

/**
 * Which picture a quiz wears. A picture is a subject, a backdrop, a colour set and sometimes its mirror image, written as one short
 * code (`trophy-0k`): 57 subjects in 64 ways each, and the twelve whole scenes in four colour sets. Nothing is stored but the code.
 * A quiz saved before the codes has only its family (`football`): its own id and words choose, so it looks the same everywhere, always.
 * The app has the same rules (lib/features/feed/looks.dart); looks.cases.json holds both to them.
 */
type Part = { name: [en: string, fr: string]; of: string; words: string; whole?: boolean; turn?: boolean };
export type Colours = readonly [top: string, bottom: string, bright: string];
export type Look = { part: string; back: number | null; colours: Colours; mirror: boolean };

const SUBJECTS = parts.subjects as unknown as Record<string, Part>, SETS = parts.sets as unknown as Record<string, Colours>, WEAR = parts.wear as Record<string, string[]>;
export const SUBJECT_KEYS = Object.keys(SUBJECTS);
/** The twelve subjects of the feed, each with a whole scene of its own. */
export const FAMILIES = Object.keys(WEAR);
export const WAYS = 64;

const begin = (words: string) => new RegExp(`\\b(?:${words})`, 'g');
const FAMILY_TESTS = (parts.families as [string, string][]).map(([k, w]) => [k, new RegExp(`\\b(?:${w})`)] as const);
const TESTS = SUBJECT_KEYS.map((k) => [k, begin(SUBJECTS[k].words)] as const);
export const plain = (text: string | null | undefined) => (text ?? '').toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '');

/** The family that suits a topic by its name; anything unknown is the world. */
export const familyOf = (name: string | null | undefined): string => { const p = plain(name); return FAMILY_TESTS.find(([, w]) => w.test(p))?.[0] ?? 'world'; };

/** The same number for the same words, on web and app (FNV-1a). */
export function seedOf(text: string): number {
  let h = 0x811c9dc5;
  for (let i = 0; i < text.length; i++) { h ^= text.charCodeAt(i) & 0xff; h = Math.imul(h, 0x01000193) >>> 0; }
  return h >>> 0;
}
export const lookCode = (part: string, way: number) => `${part}-${(way % WAYS).toString(36).padStart(2, '0')}`;
export const partOf = (code: string) => { const k = code.split('-')[0]; return k in SUBJECTS ? k : 'world'; };
export const isCode = (code: string) => /^[a-z]{2,20}-[0-9a-z]{2}$/.test(code);

const readWay = (code: string) => (isCode(code) ? parseInt(code.split('-')[1], 36) % WAYS : 0);
export function readLook(code: string): Look {
  const part = partOf(code), s = SUBJECTS[part], way = readWay(code);
  return { part, back: s.whole ? null : way & 7, colours: SETS[WEAR[s.of][(way >> 3) & 3]], mirror: way >> 5 === 1 && !s.whole && s.turn !== false };
}

export const lookName = (code: string, lang: string) => SUBJECTS[partOf(code)].name[lang === 'fr' ? 1 : 0];

/** Words staff gave a picture or a beat (the "Pictures and sounds" page). They win over a drawing's own words. */
export type WordRule = { w: string; p: string | null; b: string | null };
let RULES: (WordRule & { at: RegExp })[] = [];
export const setWordRules = (rules: WordRule[]) => { RULES = rules.map((r) => ({ ...r, w: plain(r.w), at: new RegExp(`(?<![a-z0-9])${plain(r.w).replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}(?![a-z0-9])`) })); };
const ruleFor = (text: string, what: 'p' | 'b') => { const p = plain(text); return RULES.filter((r) => r[what] && r.at.test(p)).sort((a, b) => b.w.length - a.w.length)[0]; };

/** The longest word of its own a subject finds in the text: "president" says more than "first". */
function hits(text: string): Map<string, number> {
  const p = plain(text), out = new Map<string, number>();
  if (p) for (const [k, words] of TESTS) { const n = Math.max(0, ...(p.match(words) ?? []).map((m) => m.length)); if (n) out.set(k, n); }
  const rule = p && ruleFor(p, 'p');
  if (rule) out.set(partOf(rule.p!), 100);
  return out;
}
/** Subjects that would say an answer. */
export const tellers = (answers: string[]): Set<string> => new Set(answers.flatMap((a) => [...hits(a).keys()]));

/** A subject of another family needs a word this long: short ones mean too many things. */
const FAR = 5;
export type Quiz = { id: string; scene: string; title?: string | null };
/** `answers`: what the person can pick from, when it is known, so the picture never points at one. */
export function quizLook(q: Quiz, answers: string[] = []): string {
  if (isCode(q.scene)) return q.scene;
  const seed = seedOf(q.id), home = partOf(q.scene);
  // A subject somebody picked before the codes stays that subject.
  if (!SUBJECTS[home].whole) return lookCode(home, seed);
  const bad = tellers(answers), found = [...hits(q.title ?? '')].filter(([k, n]) => !bad.has(k) && (n >= FAR || SUBJECTS[k].of === home)).map(([k, n]) => [k, n + (SUBJECTS[k].of === home ? 3 : 0)] as const);
  const top = Math.max(0, ...found.map(([, n]) => n));
  const family = SUBJECT_KEYS.filter((k) => SUBJECTS[k].of === home);
  const from = top ? found.filter(([, n]) => n === top).map(([k]) => k) : family.filter((k) => !bad.has(k));
  return lookCode((from.length ? from : family)[seed % (from.length || family.length)], Math.floor(seed / 97));
}
/** A topic's own picture, by its name: Biology and Chemistry are both science and don't look the same. */
export const topicLook = (name: string | null | undefined) => { const own = RULES.find((r) => r.p && r.w === plain(name).trim()); return own?.p ?? quizLook({ id: plain(name), scene: familyOf(name), title: name }); };
export const topicBeat = (name: string) => ruleFor(name, 'b')?.b ?? quizBeat({ id: name, beat: familyOf(name) });
/**
 * One question of a round, the same picture for everybody playing. With its choices known, another subject of the topic's family each
 * time. Without them (a live game shows the question first; a typed answer has none) the topic's own subject stays, and only what is
 * behind it changes: a subject chosen blind could point at the answer.
 */
export function questionLook(topic: string, questionId: string, answers: string[] | null): string {
  const known = answers?.filter((a) => a.trim());
  return known?.length ? quizLook({ id: questionId, scene: familyOf(topic) }, known) : lookCode(partOf(topicLook(topic)), seedOf(questionId));
}

/**
 * Pictures to offer a maker, best first: what the words say, then the subject's family, then the rest. Never one that gives an answer
 * away; the ones they or the feed used lately go last. `turn` asks for the same in other colours.
 */
export function suggest({ family, text, answers = [], used = [], turn = 0 }: { family: string; text: string; answers?: string[]; used?: string[]; turn?: number }): string[] {
  const bad = tellers(answers), found = hits(text), lately = new Set(used.map(partOf)), exact = new Set(used);
  const order = (k: string) => (lately.has(k) ? -1000 : 0) + (found.get(k) ?? 0) * 10 + (SUBJECTS[k].of === family ? 45 : 0) + (seedOf(text + k) % 9);
  return SUBJECT_KEYS.filter((k) => !bad.has(k)).map((k) => [k, order(k)] as const).sort((a, b) => b[1] - a[1]).map(([k]) => {
    let way = (seedOf(text + k) + turn * 13) % WAYS;
    for (let i = 0; i < WAYS && exact.has(lookCode(k, way)); i++) way = (way + 1) % WAYS;
    return lookCode(k, way);
  });
}
/** The same subject, dressed another way. */
export const recolour = (code: string) => lookCode(partOf(code), readWay(code) + 13);
/** No subject has a word for this: worth a new drawing (the staff page lists them). */
export const unmatched = (text: string) => hits(text).size === 0;

/** A beat's code is the same idea (`music-0c`): twelve grooves, six tunes and keys, three speeds. */
export const BEAT_WAYS = 18;
const KEYS = [0, 3, -2, 5, -4, 2], SPEEDS = [1, 0.95, 1.06];
export const beatCode = (song: string, way: number) => `${song}-${(way % BEAT_WAYS).toString(36).padStart(2, '0')}`;
export function readBeat(code: string): { song: string; shift: number; tune: number; speed: number } {
  const song = code.split('-')[0], way = isCode(code) ? parseInt(code.split('-')[1], 36) % BEAT_WAYS : 0;
  return { song: song in WEAR ? song : 'world', shift: KEYS[way % 6], tune: way % 3, speed: SPEEDS[Math.floor(way / 6)] };
}
export const quizBeat = (q: { id: string; beat: string }) => (isCode(q.beat) ? q.beat : beatCode(q.beat, Math.floor(seedOf(q.id) / 89)));
/** Six to choose from: the subject's own groove first, then others; `turn` brings six more. */
export function suggestBeats(family: string, text: string, used: string[] = [], turn = 0): string[] {
  const own = FAMILIES.includes(family) ? family : 'world', others = FAMILIES.filter((k) => k !== own).sort((a, b) => seedOf(text + a) - seedOf(text + b));
  const songs = [own, ...Array.from({ length: 5 }, (_, i) => others[(i + turn * 5) % others.length])];
  return songs.map((k) => { let way = (seedOf(text + k) + turn * 5) % BEAT_WAYS; for (let i = 0; i < BEAT_WAYS && used.includes(beatCode(k, way)); i++) way = (way + 1) % BEAT_WAYS; return beatCode(k, way); });
}
