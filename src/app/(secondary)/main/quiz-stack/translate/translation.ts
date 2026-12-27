/** One thing to translate or check (_translate_01). The server never says which answer is right. */
export type Item = {
  translation_id: string; kind: 'question' | 'topic' | 'category'; from: string; into: string; from_name: string; into_name: string; reason: string | null;
  source: { text: string; why?: string | null; image?: string | null; in?: string | null; options: { id: string; text: string }[] };
  words: Words;
};
export type Words = { text?: string; why?: string; options?: Record<string, string> };
export type Home = {
  status: string; writer_share?: number; from: string | null; into: string; proven: boolean; prove: number; approved: number; waiting: number; left_today: number;
  back: { translation_id: string; kind: string; reason: string; text: string }[]; languages: { code: string; name: string }[];
};
/** What the page has in hand: a thing, or why there is none. */
export type Hand = { status: string; item?: Item; waiting?: number };

/** What is still missing, in the order it is asked. Null: it can be sent. The server checks the same again. */
export function missing(item: Item, w: Words): 'text' | 'options' | 'why' | 'same' | 'twice' | null {
  const text = (w.text ?? '').trim(), options = item.source.options.map((o) => (w.options?.[o.id] ?? '').trim());
  if (!text) return 'text';
  if (item.kind === 'question' && text.toLowerCase() === item.source.text.trim().toLowerCase()) return 'same';
  if (options.some((o) => !o)) return 'options';
  if (new Set(options.map((o) => o.toLowerCase())).size < options.length) return 'twice';
  return item.source.why && (w.why ?? '').trim().length < 10 ? 'why' : null;
}
