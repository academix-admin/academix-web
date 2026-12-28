/**
 * The help centre (_help_01_centre): what the server's answers say, how a talk and its pages join, and the search of the answers.
 * No React. The app's help_rules.dart is the same; change both together.
 */
export const KINDS = ['broken', 'money', 'question', 'idea'] as const;
export type Kind = (typeof KINDS)[number];
export type TalkState = 'open' | 'asked' | 'done';
/** `going`: written here and not confirmed yet ('sent' once the server has it, until its own copy is read). */
export type Line = { id: number; team: boolean; note?: boolean; body: string; picture: string | null; at: string; name: string | null; image?: string | null; going?: 'sending' | 'failed' | 'sent' };
export type Person = { name: string; username: string; image: string | null };
export type Agent = { name: string; image: string | null; on: boolean; me: boolean };
export type Payment = { id: string; type: string; reference: string; coins: number; sender: string; receiver: string; at: string };
export type Talk = {
  id: string; no: number; kind: Kind; state: TalkState; stars: number | null; at: string; mine: boolean; more: boolean; lines: Line[]; agent: Agent | null; payment: Payment | null;
  place?: string; device?: string; locale?: string; email?: string | null; since?: string; from?: Person | null;
};
export type TalkRow = { id: string; no: number; kind: Kind; state: TalkState; at: string; new?: boolean; last: Line | null };
export type DeskRow = TalkRow & { waits: string; locale: string; stars: number | null; from: Person | null; taken: { name: string; at: string; me: boolean } | null };
export type After = { at: string; id: string } | null;
export type Page<T> = { items: T[]; next: After };
export type Topic = 'money' | 'play' | 'account' | 'share';
export type Article = { slug: string; topic: Topic; goes: string; title: string; body: string };
/** Answers about games with an entry: while those are shut, the answer says so. The app's help_rules.dart has the same list. */
export const aboutPaidGames = (slug: string) => ['how-paid-game', 'too-few-players', 'how-ranked', 'prize-checked', 'play-credit', 'invite'].includes(slug);
export type Trouble = { id: number; level: 'slow' | 'down'; words: string; at: string; ended: string | null };
export type HelpPublic = { articles: Article[]; status: Trouble[]; team: { name: string; image: string | null; on: boolean }[]; minutes: number | null };
export type HelpMe = { new: number; last: TalkRow | null; agent: boolean; admin: boolean; duty: boolean; listed: boolean; waiting: number | null };

export const MAX = 2000;
export const TOPICS: Topic[] = ['money', 'play', 'account', 'share'];
/** The i18n key for an answer that did not go through. 'offline': nothing came back at all. */
export function helpWords(status: string | null | undefined): string {
  switch (status) {
    case 'Tell.short': return 'hc_short';
    case 'Tell.long': return 'hc_long';
    case 'Tell.email': return 'hc_email_bad';
    case 'Tell.too_many': return 'hc_many';
    case 'Tell.picture': return 'pic_failed';
    case 'Tell.taken': return 'hd_taken';
    case 'Tell.no_person': return 'hd_no_person';
    case 'offline': return 'hc_offline';
    default: return 'share_err_generic';
  }
}
export const stateWords = (s: TalkState): string => (s === 'done' ? 'hc_settled' : s === 'asked' ? 'hc_answered' : 'hc_waiting');

/** How long an answer usually takes, only when enough have been answered to know. */
export function waitWords(minutes: number | null | undefined): [key: string, n: number] | null {
  if (!minutes) return null;
  if (minutes < 60) return ['hc_wait_minutes', Math.max(5, Math.ceil(minutes / 5) * 5)];
  const hours = Math.ceil(minutes / 60);
  return hours < 24 ? ['hc_wait_hours', hours] : ['hc_wait_days', Math.ceil(hours / 24)];
}

const plain = (s: string) => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[\u2019']/g, '').toLowerCase();
const SMALL = new Set(['the', 'and', 'not', 'are', 'but', 'for', 'you', 'can', 'what', 'how', 'why', 'does', 'have', 'has', 'with', 'les', 'des', 'une', 'est', 'pas', 'mon', 'mes', 'que', 'pour', 'qui', 'dans', 'comment', 'pourquoi']);
/** The answers that fit what somebody typed, best first. A word counts more in the title; the start of a word is enough. */
export function findArticles(list: Article[], text: string): Article[] {
  const words = plain(text).split(/[^a-z0-9]+/).filter((x) => x.length > 2 && !SMALL.has(x));
  if (!words.length) return [];
  const has = (hay: string[], x: string) => hay.some((h) => h.startsWith(x) || (h.length > 3 && x.startsWith(h)));
  return list.map((a, i) => {
    const title = plain(a.title).split(/[^a-z0-9]+/), body = plain(a.body).split(/[^a-z0-9]+/);
    return { a, i, score: words.reduce((n, x) => n + (has(title, x) ? 3 : has(body, x) ? 1 : 0), 0) };
  }).filter((x) => x.score >= Math.min(3, words.length)).sort((x, y) => y.score - x.score || x.i - y.i).map((x) => x.a);
}

/** An answer's text as it is drawn: plain lines, numbered steps, or a list. */
export type Block = { type: 'p' | 'ol' | 'ul'; items: string[] };
export function blocksOf(body: string): Block[] {
  const out: Block[] = [];
  for (const line of body.split('\n').map((x) => x.trim()).filter(Boolean)) {
    const step = /^\d+\.\s+(.*)$/.exec(line), dot = /^-\s+(.*)$/.exec(line), type = step ? 'ol' : dot ? 'ul' : 'p', text = (step ?? dot)?.[1] ?? line, last = out[out.length - 1];
    if (type !== 'p' && last?.type === type) last.items.push(text); else out.push({ type, items: [text] });
  }
  return out;
}

/** The server's newest lines over what is held: older lines already read stay, and what was written here gives way to the server's own copy. */
export function mergeTalk(held: Talk | null, fresh: Talk): Talk {
  if (!held || held.id !== fresh.id) return fresh;
  const first = fresh.lines[0]?.id ?? Infinity, older = held.lines.filter((l) => !l.going && l.id < first), had = new Set(held.lines.filter((l) => !l.going).map((l) => l.id));
  const came = fresh.lines.filter((l) => !had.has(l.id));
  const going = held.lines.filter((l) => {
    if (!l.going || l.going === 'sent') return false;
    const i = came.findIndex((c) => c.team === l.team && c.body === l.body && c.picture === l.picture);
    if (i >= 0) came.splice(i, 1);
    return i < 0;
  });
  return { ...fresh, more: older.length ? held.more : fresh.more, lines: [...older, ...fresh.lines, ...going] };
}
export const olderTalk = (held: Talk, page: Talk): Talk => {
  const got = new Set(held.lines.map((l) => l.id));
  return { ...held, more: page.more, lines: [...page.lines.filter((l) => !got.has(l.id)), ...held.lines] };
};
export function nextPage<T extends { id: string }>(held: Page<T>, page: Page<T>): Page<T> {
  const got = new Set(held.items.map((x) => x.id));
  return { items: [...held.items, ...page.items.filter((x) => !got.has(x.id))], next: page.next };
}

/** A payment in words: its name's key, and where it stands. */
export function paymentWords(p: Payment): { name: string; state: string } {
  const type = p.type.replace('TransactionType.', ''), side = (type === 'withdraw' || type === 'quiz' || type === 'participation' ? p.receiver : p.sender).replace('TransactionStatus.', '');
  return {
    name: ['top_up', 'withdraw', 'quiz', 'participation', 'buy_in', 'payment'].includes(type) ? `tx_type_${type}` : 'tx_type_other',
    state: side === 'failed' && type === 'quiz' ? 'tx_status_returned' : ['success', 'pending', 'failed', 'cancelled'].includes(side) ? `tx_status_${side}` : 'tx_status_unknown',
  };
}
