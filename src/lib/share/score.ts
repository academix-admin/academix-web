/**
 * "I got 4 out of 5": the score a shared link carries (`?s=4-5`), so its preview is a dare. Two small numbers and nothing else, because
 * anyone can type an address and we draw what it says.
 */
export type Score = { n: number; total: number };
export function readScore(v: string | string[] | null | undefined): Score | null {
  const m = /^(\d{1,2})-(\d{1,2})$/.exec((Array.isArray(v) ? v[0] : v) ?? '');
  const n = Number(m?.[1]), total = Number(m?.[2]);
  return m && total > 0 && n <= total ? { n, total } : null;
}
/** The question someone was looking at when they shared (`?q=` and the first eight of its id): the link opens on it. */
export const readQuestion = (v: string | string[] | null | undefined): string | null => /^[0-9a-f]{8}$/.exec((Array.isArray(v) ? v[0] : v) ?? '')?.[0] ?? null;
export const withQuestion = (path: string, id?: string | null): string => (id && readQuestion(id.slice(0, 8)) ? `${path}${path.includes('?') ? '&' : '?'}q=${id.slice(0, 8)}` : path);
export const withScore = (path: string, s?: Score | null): string => (s && readScore(`${s.n}-${s.total}`) ? `${path}${path.includes('?') ? '&' : '?'}s=${s.n}-${s.total}` : path);
