/**
 * Which link brought someone (`…?via=name`; _grow_01_desk). An advert, a reel or a school has its own link, and the growth desk shows how many
 * came by it, played and came back. Kept on this device for 30 days, so signing up later still counts for the link that brought them.
 */
export const FROM_KEY = 'ax:via';
export type CameFrom = { slug: string; at: number; opened: boolean; told: string[] };
const DAY = 86_400_000;

/** The link's name in an address, if it is one we could have made. */
export const slugIn = (search: string) => {
  const v = new URLSearchParams(search).get('via')?.toLowerCase() ?? '';
  return /^[a-z0-9][a-z0-9-]{1,29}$/.test(v) ? v : null;
};

/** What is kept, after this visit. The first link wins until it is 30 days old. */
export function keepFrom(kept: string | null, slug: string | null, now: number): CameFrom | null {
  let was: CameFrom | null = null;
  try { const v = JSON.parse(kept ?? 'null'); if (v && typeof v.slug === 'string' && now - v.at < 30 * DAY) was = { slug: v.slug, at: v.at, opened: v.opened === true, told: Array.isArray(v.told) ? v.told : [] }; } catch { /* unreadable: as if nothing was kept */ }
  return was ?? (slug ? { slug, at: now, opened: false, told: [] } : null);
}
