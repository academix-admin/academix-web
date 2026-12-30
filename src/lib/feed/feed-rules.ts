import type { DraftQuiz } from '@/lib/share/share-rules';
import type { SealKind } from '@/components/Seal/Seal';

/**
 * The quiz feed's rules (ACADEMIX_PLAN Part XI): what a card is, which cards stay on the phone, and what the phone tells the
 * server about them. The app's feed_rules.dart is the same list.
 */
export type FeedMode = 'you' | 'following';
export type FeedMaker = { id: string; username: string; name: string; image: string | null; official: boolean; seal?: SealKind; me: boolean; following: boolean };
/**
 * How a quiz plays (owner, 30 Dec 2026: five questions marked at once were "too short", "too easy"). `quick`: marked in the tap.
 * `blind`: answers are only taken, and all marked together at the end. `climb`: ten, easy first and hard last. `fire`: true or false, ten seconds each.
 */
export type FeedStyle = 'quick' | 'blind' | 'climb' | 'fire';
export type FeedQuiz = {
  id: string; code: string; title: string; topic: string; topic_name: string; subject?: string | null; scene: string; beat: string; checked: boolean; asked?: 'waiting' | 'no' | null;
  questions: number; likes: number; plays: number; finish: number | null; comments: number; maker: FeedMaker; liked: boolean; saved: boolean; played: boolean; style?: FeedStyle;
};
/** Its answer may not be marked yet: they still have the rest of a "No peeking" quiz to play. */
export const sealed = (c: Pick<FeedQuiz, 'style' | 'played'>) => c.style === 'blind' && !c.played;
/** What a card says about how it plays, as an i18n key; an ordinary quiz says nothing. */
export const styleKey = (s: FeedStyle | undefined) => (s && s !== 'quick' ? `fd_style_${s}` : null);
/** A climb says when it gets steeper: three easy ones, four in the middle, three hard ones. */
export const climbKey = (style: FeedStyle | undefined, n: number) => (style !== 'climb' ? null : n === 4 ? 'fd_climb_mid' : n === 8 ? 'fd_climb_top' : null);
export type FeedQuestion = { id: string; body: string; note: string | null; percent: number | null; correct: string; options: { id: string; body: string }[] };
export type FeedCard = FeedQuiz & { why: string[]; again: boolean; question: FeedQuestion };
export type FeedTopic = { key: string; name: string; picked: boolean; weight: number };
export type FeedEvent = { q: string; k: 'show' | 'skip' | 'answer'; o?: string };
export type FeedAnswer = { id: string; body: string; note: string | null; correct: string; words: string };

/** Ask for more while this many are still ahead, so nobody waits at the end. */
export const FEED_AHEAD = 3;
/** Swiped away faster than this without an answer: not for them. */
export const SKIP_MS = 1800;
/** Cards kept behind you; older ones are dropped so a long sitting stays light. */
export const KEEP_BEHIND = 30;
export const PICK_MIN = 3;
const MAX_EVENTS = 100;

export const needsMore = (count: number, at: number) => count - at - 1 <= FEED_AHEAD;

/** New cards after the old ones, no question twice; `dropped` is how many old ones left the front. */
export function mergeCards(have: FeedCard[], next: FeedCard[], at: number): { cards: FeedCard[]; dropped: number } {
  const known = new Set(have.map((c) => c.question.id));
  const dropped = Math.max(0, at - KEEP_BEHIND);
  return { cards: [...have.slice(dropped), ...next.filter((c) => !known.has(c.question.id))], dropped };
}

/** One line per question: an answer replaces "seen", a second answer to the same question is not news. */
export function addEvent(queue: FeedEvent[], e: FeedEvent): FeedEvent[] {
  const old = queue.find((x) => x.q === e.q);
  if (old && (old.k === 'answer' || e.k !== 'answer')) return queue;
  return [...queue.filter((x) => x.q !== e.q), e].slice(-MAX_EVENTS);
}
/** A visitor's phone remembers which subjects they answer and which they pass over (_search_02 does the same for an account). */
export type Taste = Record<string, number>;
export const LIKED = 2;
export function tasted(t: Taste, subject: string | null | undefined, by: number): Taste {
  if (!subject) return t;
  const now = t[subject] ?? 0;
  return { ...t, [subject]: Math.max(-4, Math.min(10, now + (by > 0 ? by * (1 - Math.max(now, 0) / 10) : by))) };
}
export const topSubject = (t: Taste): string | null => Object.entries(t).filter(([, w]) => w >= LIKED).sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))[0]?.[0] ?? null;
/** Everybody's cards with theirs in between, one for one and never two of a subject running; what they keep passing over goes last. */
export function mixIn(all: FeedCard[], own: FeedCard[], t: Taste): FeedCard[] {
  const seen = new Set<string>(), take = (c: FeedCard) => !seen.has(c.question.id) && Boolean(seen.add(c.question.id));
  const mine = own.filter(take), rest = all.filter(take).sort((a, b) => Number((t[a.subject ?? ''] ?? 0) <= -2) - Number((t[b.subject ?? ''] ?? 0) <= -2));
  const out: FeedCard[] = [];
  for (const c of rest) {
    if (mine.length && out[out.length - 1]?.subject !== mine[0].subject && c.subject !== mine[0].subject) out.push(mine.shift()!);
    out.push(c);
  }
  return out;
}

/** What is left once `sent` has arrived; anything added meanwhile stays. */
export const afterSend = (queue: FeedEvent[], sent: FeedEvent[]) => queue.filter((x) => !sent.some((s) => s.q === x.q && s.k === x.k));

/** The visitor's feed: the quiz they were sent first, and now and then a screen that says what an account adds. A member never sees it. */
export type VisitorItem = { kind: 'lead' } | { kind: 'join'; n: number } | { kind: 'story'; n: number } | { kind: 'card'; card: FeedCard };
export const JOIN_FIRST = 5, JOIN_EVERY = 12;
/** A story to steer, now and then between the quizzes: never the same one twice, and none once each has come. */
export const STORY_FIRST = 3, STORY_EVERY = 11;
export function visitorItems(cards: FeedCard[], lead: boolean, member: boolean, stories = 0): VisitorItem[] {
  const out: VisitorItem[] = lead ? [{ kind: 'lead' }] : [];
  cards.forEach((card, i) => {
    out.push({ kind: 'card', card });
    const s = (i + 1 - STORY_FIRST) / STORY_EVERY;
    if (Number.isInteger(s) && s >= 0 && s < stories) out.push({ kind: 'story', n: s });
    if (!member && (i + 1 === JOIN_FIRST || (i + 1 > JOIN_FIRST && (i + 1 - JOIN_FIRST) % JOIN_EVERY === 0))) out.push({ kind: 'join', n: i + 1 });
  });
  return out;
}

/** How a round went, as an i18n key: half right or better is a good one. */
export const roundWords = (right: number, total: number, none = 'fd_tough_one') => (right === total ? 'fd_perfect' : right * 2 >= total ? 'fd_good' : right ? 'fd_fair' : none);
/** What the person is told after answering, as an i18n key. */
export function verdict(q: FeedQuestion, chosen: string): { key: string; n?: string } {
  const right = chosen === q.correct;
  if (q.percent === null) return { key: right ? 'fd_right' : 'fd_wrong' };
  if (right) return q.percent < 50 ? { key: 'fd_right_few', n: String(q.percent) } : { key: 'fd_right' };
  return { key: 'fd_wrong_n', n: String(q.percent) };
}

/** 1,240 -> "1.2K", in the reader's language. */
export const short = (n: number, lang: string) => new Intl.NumberFormat(lang, { notation: 'compact', maximumFractionDigits: 1 }).format(n);

/** Posting to the feed: a picture and a beat are not optional (owner, 25 Dec). One question is enough. */
export type FeedDress = { topic: string | null; scene: string | null; beat: string | null };
export function dressProblem(d: FeedDress): string | null {
  if (!d.topic) return 'fd_need_topic';
  if (!d.scene) return 'fd_need_picture';
  if (!d.beat) return 'fd_need_beat';
  return null;
}
/** A feed quiz needs no title of its own: the first question names it. */
export function feedTitle(d: DraftQuiz): string {
  const own = d.title.trim();
  if (own.length >= 3) return own;
  const first = d.questions[0]?.body.trim() ?? '';
  return first.length > 80 ? `${first.slice(0, 79).trimEnd()}…` : first;
}

const ERRORS: Record<string, string> = {
  feed_topic_needed: 'fd_need_topic', feed_picture_needed: 'fd_need_picture', feed_beat_needed: 'fd_need_beat',
  share_quiz_limit: 'share_err_limit', share_invalid_quiz: 'share_err_invalid', share_sign_up_required: 'share_err_sign_up',
};
export const feedErrorKey = (message: string | null | undefined) => (message && ERRORS[message]) || 'share_err_generic';
/** The feed's functions are not on this database yet: the Quiz tab stays as it was. */
export const feedMissing = (code: string | undefined | null) => code === 'PGRST202' || code === '42883';
