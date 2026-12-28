/** What the person may do with money today (`what_is_open`): games with an entry, adding money, taking it out; and "Tell me when they open". */
export type Open = { games: boolean; add: boolean; out: boolean; tell: boolean; told: boolean };

/** Until the server has answered, nothing is hidden: the service still refuses what is shut. */
export const ALL_OPEN: Open = { games: true, add: true, out: true, tell: false, told: false };

/** The server's words as our shape; anything else is null, so what was known stays. */
export function readOpen(x: unknown): Open | null {
  const o = x as Partial<Record<keyof Open, unknown>> | null;
  if (!o || typeof o.games !== 'boolean' || typeof o.add !== 'boolean' || typeof o.out !== 'boolean') return null;
  return { games: o.games, add: o.add, out: o.out, tell: o.tell === true, told: o.told === true };
}
