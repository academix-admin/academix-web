// Which days a statement covers (statement-days.test.ts); academix-app's statement_days.dart, rule for rule. Days are the person's own calendar days.
export type Period = 'month' | 'last' | 'm3' | 'm6' | 'm12' | 'own';
export type Days = { from: string; to: string };
/** The service refuses more than this. */
export const MOST_DAYS = 366;

export const ymd = (d: Date) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
export const dayOf = (s: string) => { const [y, m, d] = s.split('-').map(Number); return new Date(y, m - 1, d); };
/** How many days, both ends counted. */
export const daysIn = (x: Days) => Math.round((Date.parse(x.to) - Date.parse(x.from)) / 864e5) + 1;

/** The day after the same date `n` months ago (or that month's last day), so 12 months never covers one day twice. */
function monthsBack(now: Date, n: number) {
  const last = new Date(now.getFullYear(), now.getMonth() - n + 1, 0).getDate();
  return new Date(now.getFullYear(), now.getMonth() - n, Math.min(now.getDate(), last) + 1);
}

/** The days a choice means today; null while the days are still to be picked, or when they are the wrong way round or too many. */
export function daysOf(p: Period | null, own: Partial<Days>, now = new Date()): Days | null {
  const y = now.getFullYear(), m = now.getMonth(), to = ymd(now);
  switch (p) {
    case 'month': return { from: ymd(new Date(y, m, 1)), to };
    case 'last': return { from: ymd(new Date(y, m - 1, 1)), to: ymd(new Date(y, m, 0)) };
    case 'm3': return { from: ymd(monthsBack(now, 3)), to };
    case 'm6': return { from: ymd(monthsBack(now, 6)), to };
    case 'm12': return { from: ymd(monthsBack(now, 12)), to };
    case 'own': return own.from && own.to && own.from <= own.to && daysIn(own as Days) <= MOST_DAYS ? (own as Days) : null;
    default: return null;
  }
}

/** "Dec 1 – 27, 2026", each language its own way. */
export const sayDays = (x: Days, lang: string) => new Intl.DateTimeFormat(lang, { day: 'numeric', month: 'short', year: 'numeric' }).formatRange(dayOf(x.from), dayOf(x.to));
export const sayDay = (s: string, lang: string) => dayOf(s).toLocaleDateString(lang, { day: 'numeric', month: 'short', year: 'numeric' });
export const isEmail = (s: string) => /^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)*\.[a-zA-Z]{2,}$/.test(s.trim());
