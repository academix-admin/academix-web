/** A day and a time, short: "28 Dec, 3:20 PM". Empty when there is none. The app's `momentWords` is the same. */
export const momentWords = (iso: unknown, lang: string): string => {
  const at = new Date(String(iso ?? ''));
  return Number.isNaN(at.getTime()) ? '' : at.toLocaleString(lang, { day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' });
};
