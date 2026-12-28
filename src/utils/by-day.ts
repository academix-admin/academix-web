const dayOf = (at: Date) => new Date(at.getFullYear(), at.getMonth(), at.getDate()).getTime();

/** In the order given, a heading for each day: Today, Yesterday, then the date. */
export function byDay<T>(list: T[], when: (x: T) => string, lang: string, now = new Date()): { day: number; name: string; list: T[] }[] {
  const out: { day: number; name: string; list: T[] }[] = [], today = dayOf(now);
  for (const x of list) {
    const day = dayOf(new Date(when(x))), last = out[out.length - 1];
    if (last?.day === day) { last.list.push(x); continue; }
    const ago = Math.round((today - day) / 864e5), at = new Date(day);
    const name = ago === 0 || ago === 1 ? new Intl.RelativeTimeFormat(lang, { numeric: 'auto' }).format(-ago, 'day')
      : at.toLocaleDateString(lang, { weekday: 'short', day: 'numeric', month: 'long', ...(at.getFullYear() === now.getFullYear() ? {} : { year: 'numeric' }) });
    out.push({ day, name: name.charAt(0).toUpperCase() + name.slice(1), list: [x] });
  }
  return out;
}
