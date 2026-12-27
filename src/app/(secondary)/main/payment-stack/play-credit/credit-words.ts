// What one play credit is, in plain facts, apart from how it is drawn (credit-words.test.ts). The words are keys: the row translates them.
import type { PlayCredit } from '@/lib/stacks/play-credit-stack';

export type CreditKind = 'level' | 'first' | 'report' | 'invite' | 'change' | 'gift' | 'group' | 'advert' | 'hunt' | 'label' | 'reward';
const KINDS: Record<string, CreditKind> = {
  LEVEL: 'level', FIRST: 'first', 'FIRST GAME': 'first', REPORT: 'report', REFERRAL: 'invite', INVITE: 'invite', 'USER CODE': 'change', GIFT: 'gift', GROUP: 'group', ADVERT: 'advert', HUNT: 'hunt', LABEL: 'label', 'REDEEM CODE': 'reward', '': 'reward',
};
const key = (s: string | null) => (s ?? '').trim().toUpperCase();

/** Where it came from: a source the server knows, else a promotion under its own name, as written. */
export function creditFrom(c: Pick<PlayCredit, 'source' | 'description'>): { kind: CreditKind; name: string | null } {
  const kind = (key(c.source) && KINDS[key(c.source)]) || KINDS[key(c.description)];
  return kind ? { kind, name: null } : { kind: 'reward', name: c.description!.trim() };
}

export type TimeLeft = { say: 'none' } | { say: 'hours' | 'days'; n: number; soon: boolean } | { say: 'date'; soon: false };
/** Hours on its last day, days for two weeks, then the date. `soon`: under three days. */
export function timeLeft(expires: string | null, now = Date.now()): TimeLeft {
  if (!expires) return { say: 'none' };
  const hours = Math.max(1, Math.ceil((Date.parse(expires) - now) / 36e5)), days = Math.floor(hours / 24);
  return days < 1 ? { say: 'hours', n: hours, soon: true } : days <= 14 ? { say: 'days', n: days, soon: days < 3 } : { say: 'date', soon: false };
}

/** What has to be used first: everything that goes on the same day as the first to go. */
export function firstToGo(credits: Pick<PlayCredit, 'expires' | 'remaining'>[]): { amount: number; at: string } | null {
  const dated = credits.filter((c) => c.expires).sort((a, b) => Date.parse(a.expires!) - Date.parse(b.expires!));
  if (!dated.length) return null;
  const day = (s: string) => new Date(s).toDateString(), at = dated[0].expires!;
  return { at, amount: dated.filter((c) => day(c.expires!) === day(at)).reduce((n, c) => n + Number(c.remaining), 0) };
}
