import { describe, expect, it } from 'vitest';
import { answersProblem, builtOptions, EMPTY, markRight, optionPictures, whyProblem, withType, type QuestionDraft } from './question-rules';

const words = { yes: 'True', no: 'False' };
const four = ['Lagos', 'Abuja', 'Kano', 'Jos'].map((text, i) => ({ text, right: i === 1, image: i === 2 ? 'k.jpg' : '' }));
const d = (p: Partial<QuestionDraft>): QuestionDraft => ({ ...EMPTY, ...p });

describe('a question', () => {
  it('needs four different options and one right answer', () => {
    expect(answersProblem(d({ type: 'one_choice' }))).toBe('aq2_need_four');
    expect(answersProblem(d({ type: 'one_choice', choices: four }))).toBeNull();
    expect(answersProblem(d({ type: 'one_choice', choices: four.map((c) => ({ ...c, right: false })) }))).toBe('aq2_need_one_right');
    expect(answersProblem(d({ type: 'one_choice', choices: four.map((c, i) => (i === 3 ? { ...c, text: ' lagos ' } : c)) }))).toBe('aq2_same_options');
    expect(answersProblem(d({ type: 'multiple_choice', choices: four }))).toBe('aq2_need_two_right');
  });
  it('needs a right value inside a real range, and takes zero', () => {
    const s = (min: string, max: string, value: string) => answersProblem(d({ type: 'slider', slider: { min, max, value, unit: '' } }));
    expect(s('', '10', '5')).toBe('aq2_need_range'); expect(s('10', '1', '5')).toBe('aq2_need_range');
    expect(s('0', '10', '11')).toBe('aq2_need_value'); expect(s('0', '10', '0')).toBeNull();
  });
  it('is sent with blank options left out, and pictures follow their option', () => {
    const q = d({ type: 'one_choice', choices: [{ text: ' ', right: false, image: 'lost.jpg' }, ...four] });
    expect(builtOptions(q, words).map((o) => o.option)).toEqual(['Lagos', 'Abuja', 'Kano', 'Jos']);
    expect(optionPictures(q)).toEqual([{ n: 2, image: 'k.jpg' }]);
    expect(builtOptions(d({ type: 'true_false', tf: false }), words).map((o) => o.is_correct)).toEqual([false, true]);
    expect(optionPictures(d({ type: 'true_false', tf: false, choices: four }))).toEqual([]);
  });
  it('keeps one mark where one is allowed, and drops marks that change meaning', () => {
    const one = d({ type: 'one_choice', choices: four });
    expect(markRight(one, 0).map((c) => c.right)).toEqual([true, false, false, false]);
    expect(markRight(d({ type: 'multiple_choice', choices: four }), 0).map((c) => c.right)).toEqual([true, true, false, false]);
    expect(withType(one, 'multiple_choice').choices[1].right).toBe(true);
    expect(withType(one, 'reverse').choices.some((c) => c.right)).toBe(false);
  });
  it('needs a reason, a source, and a signature on an AI draft', () => {
    const w = { why: 'It became the capital in 1991', source: 'Britannica' };
    expect(whyProblem(d({}))).toBe('aq2_need_explanation'); expect(whyProblem(d(w))).toBeNull();
    expect(whyProblem(d({ ...w, ai: true }))).toBe('aq2_need_checked'); expect(whyProblem(d({ ...w, ai: true, checked: true }))).toBeNull();
  });
});
