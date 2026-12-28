import { CAPS } from '@/lib/word-caps';

/** What a question needs before it can be sent, and how the server takes it. The app's twin is `question_rules.dart`. */
export type QuestionType = 'one_choice' | 'multiple_choice' | 'true_false' | 'slider' | 'fill_gap' | 'reverse';
export const TYPES: QuestionType[] = ['one_choice', 'true_false', 'multiple_choice', 'fill_gap', 'slider', 'reverse'];
export const listed = (type: QuestionType | null): boolean => type === 'one_choice' || type === 'multiple_choice' || type === 'reverse';

export type Choice = { text: string; right: boolean; image: string };
/** The question is in, but these parts of it did not save yet. */
export type Unsaved = { id: string; note: boolean; practice: boolean; image: boolean; options: { id: string; image: string }[] };
export type QuestionDraft = {
  at: number; text: string; image: string; type: QuestionType | null; time: string | null; choices: Choice[]; tf: boolean | null;
  slider: { min: string; max: string; unit: string; value: string }; gap: string; why: string; source: string;
  /** From an AI draft: where to look, and whether the person signed that they checked it. */
  hint: string; ai: boolean; checked: boolean; practice: boolean; unsaved: Unsaved | null;
};
export const blankChoices = (): Choice[] => Array.from({ length: 4 }, () => ({ text: '', right: false, image: '' }));
export const EMPTY: QuestionDraft = {
  at: 0, text: '', image: '', type: null, time: null, choices: blankChoices(), tf: null, slider: { min: '', max: '', unit: '', value: '' }, gap: '',
  why: '', source: '', hint: '', ai: false, checked: false, practice: false, unsaved: null,
};

export type SentOption = { id: number; option: string; is_correct: boolean; min: number | null; max: number | null; unit: string | null };
const written = (d: QuestionDraft) => d.choices.filter((c) => c.text.trim());
const num = (v: string): number | null => (v.trim() !== '' && Number.isFinite(Number(v)) ? Number(v) : null);

export function builtOptions(d: QuestionDraft, words: { yes: string; no: string }): SentOption[] {
  const plain = (option: string, right: boolean, i: number): SentOption => ({ id: i, option, is_correct: right, min: null, max: null, unit: null });
  if (listed(d.type)) return written(d).map((c, i) => plain(c.text.trim(), c.right, i));
  if (d.type === 'true_false') return [plain(words.yes, d.tf === true, 0), plain(words.no, d.tf === false, 1)];
  if (d.type === 'slider') return [{ id: 0, option: d.slider.value.trim(), is_correct: true, min: num(d.slider.min), max: num(d.slider.max), unit: d.slider.unit.trim() || null }];
  if (d.type === 'fill_gap') return [plain(d.gap.trim(), true, 0)];
  return [];
}
/** The options' pictures by the number each option is sent under. */
export const optionPictures = (d: QuestionDraft): { n: number; image: string }[] =>
  (listed(d.type) ? written(d).map((c, n) => ({ n, image: c.image })).filter((c) => c.image) : []);

/** What is missing in the answers, as a string key; null when they are ready. */
export function answersProblem(d: QuestionDraft): string | null {
  if (!d.type) return 'aq2_need_type';
  if (listed(d.type)) {
    const w = written(d), right = w.filter((c) => c.right).length;
    if (w.length < 4) return 'aq2_need_four';
    if (w.some((c) => c.text.trim().length > CAPS.answer)) return 'cap_answer';
    if (new Set(w.map((c) => c.text.trim().toLowerCase())).size !== w.length) return 'aq2_same_options';
    if (d.type === 'one_choice' && right !== 1) return 'aq2_need_one_right';
    if (d.type === 'multiple_choice' && right < 2) return 'aq2_need_two_right';
    if (d.type === 'reverse' && right !== 1) return 'aq2_need_one_wrong';
  }
  if (d.type === 'true_false' && d.tf === null) return 'aq2_need_tf';
  if (d.type === 'slider') {
    const min = num(d.slider.min), max = num(d.slider.max), v = num(d.slider.value);
    if (min === null || max === null || max <= min) return 'aq2_need_range';
    if (v === null || v < min || v > max) return 'aq2_need_value';
  }
  if (d.type === 'fill_gap' && !d.gap.trim()) return 'aq2_need_answer';
  return null;
}
export function whyProblem(d: QuestionDraft): string | null {
  if (d.why.trim().length < 10) return 'aq2_need_explanation';
  if (d.source.trim().length < 4) return 'aq2_need_source';
  return d.ai && !d.checked ? 'aq2_need_checked' : null;
}

/** One right answer where only one is allowed; several where several are. */
export function markRight(d: QuestionDraft, i: number): Choice[] {
  const on = !d.choices[i].right, only = d.type !== 'multiple_choice';
  return d.choices.map((c, j) => (j === i ? { ...c, right: on } : on && only ? { ...c, right: false } : c));
}
/** Another way to answer keeps what was typed; marks that no longer make sense are taken off. */
export function withType(d: QuestionDraft, type: QuestionType): QuestionDraft {
  if (type === d.type) return d;
  const keep = listed(type) && listed(d.type) && type !== 'reverse' && d.type !== 'reverse' && (type === 'multiple_choice' || d.choices.filter((c) => c.right).length <= 1);
  return { ...d, type, choices: keep ? d.choices : d.choices.map((c) => ({ ...c, right: false })) };
}

/** The server writes the kinds of question in capitals. */
export const sentence = (s: string) => (s === s.toUpperCase() ? s.charAt(0) + s.slice(1).toLowerCase() : s);
