/**
 * The drawn parts (public/scenes), each asked for once, when a picture first needs it, and kept while the page is open. Until it
 * arrives the picture is its colours; if it can't come, it stays that way and the next picture asks again.
 */
const have = new Map<string, string>(), asked = new Set<string>(), listeners = new Set<() => void>();

export function loadPart(key: string) {
  if (typeof window === 'undefined' || asked.has(key)) return;
  asked.add(key);
  fetch(`/scenes/${key}.svg`).then(async (r) => {
    const text = r.ok ? await r.text() : '';
    if (!text.startsWith('<svg')) throw new Error(`scene ${key}: ${r.status}`);
    have.set(key, text.slice(text.indexOf('>') + 1, text.lastIndexOf('</svg>')));
    listeners.forEach((f) => f());
  }).catch(() => { asked.delete(key); });
}
export const partFile = (key: string) => have.get(key) ?? null;
export const onParts = (f: () => void) => { listeners.add(f); return () => { listeners.delete(f); }; };
