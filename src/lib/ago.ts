/** "3 minutes ago", "yesterday", "2 months ago", in the reader's language. */
export function ago(iso: string, lang: string, now = Date.now()): string {
  const s = Math.round((new Date(iso).getTime() - now) / 1000), far = Math.abs(s);
  const said = (n: number, unit: Intl.RelativeTimeFormatUnit) => new Intl.RelativeTimeFormat(lang, { numeric: 'auto' }).format(n, unit);
  // Within 45 s either way is "now": the server's clock can run a little ahead of this device's.
  if (s > -45) return said(0, 'second');
  if (far < 60) return said(s, 'second');
  if (far < 3600) return said(Math.round(s / 60), 'minute');
  if (far < 86400) return said(Math.round(s / 3600), 'hour');
  if (far < 86400 * 45) return said(Math.round(s / 86400), 'day');
  return said(Math.round(s / (86400 * 30.44)), 'month');
}
