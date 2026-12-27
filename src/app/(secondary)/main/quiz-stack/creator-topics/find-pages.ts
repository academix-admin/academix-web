/** How the creator lists are read: by part (`private`, `recent`, `favourite`, `creator`, `reviewer`), a page at a time. */
export const PAGE = 20;
/** Yours come split by time: changed in 7 days, kept, the rest. Only the rest has pages, so the first two are read whole. */
export const MINE = ['recent', 'favourite', 'private'];
const PAGED = ['private', 'creator', 'reviewer'];
export const pageSize = (kind: string) => (PAGED.includes(kind) ? PAGE : 100);

export type Read<T> = { rows: T[]; next: string | null };
export type Reader<T> = (kind: string, after: string | null, words?: string) => Promise<Read<T> | null>;
/** The parts with more to read, and where each goes on. */
export type FindCursor = Record<string, string>;

export const once = <T>(list: T[], id: (one: T) => string): T[] => { const seen = new Set<string>(); return list.filter((x) => !seen.has(id(x)) && !!seen.add(id(x))); };
/** Where the part goes on after these rows, or null at its end. */
export const nextAfter = <T extends { sortCreatedId: string; sortUpdatedId: string }>(kind: string, rows: T[]): string | null =>
  PAGED.includes(kind) && rows.length === PAGE ? (kind === 'private' ? rows[PAGE - 1].sortCreatedId : rows[PAGE - 1].sortUpdatedId) || null : null;

/** A search over every part at once, for the search page. One part failing fails the page, so "nothing found" is only said when true. */
export const findPages = <T>(kinds: string[], read: Reader<T>, id: (one: T) => string) =>
  async (cursor: FindCursor | undefined, text: string): Promise<{ data: T[]; cursor?: FindCursor }> => {
    const words = text.trim();
    if (!words) return { data: [] };
    const next: FindCursor = {}, rows: T[] = [];
    await Promise.all((cursor ? Object.keys(cursor) : kinds).map(async (kind) => ({ kind, got: await read(kind, cursor?.[kind] ?? null, words) }))).then((parts) => {
      for (const { kind, got } of parts) {
        if (!got) throw new Error('find');
        rows.push(...got.rows);
        if (got.next) next[kind] = got.next;
      }
    });
    return { data: once(rows, id), cursor: Object.keys(next).length ? next : undefined };
  };
