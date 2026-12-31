import { describe, it, expect } from 'vitest';
import {
  draftProblem, draftPayload, starterDraft, nameOk, tidyName, formatMs, errorKey, startRefusal, ranOut, previewQuestions, SHARE_CODE,
  boxStep, buildingProblem, emptyBuilding, fromQuestion, toQuestion, type DraftQuiz,
} from './share-rules';

const good = (): DraftQuiz => ({
  title: 'How well do you know Ada?',
  seconds: 20,
  questions: Array.from({ length: 5 }, (_, i) => ({
    body: `Q${i + 1}`,
    options: [{ body: 'yes', correct: true }, { body: 'no', correct: false }],
  })),
});

describe('coming back to a quiz left half-way', () => {
  it('a question whose time is gone is passed over', () => { expect(ranOut({ starts_in_ms: 0, left_ms: 0 })).toBe(true); expect(ranOut({ left_ms: 1500 })).toBe(true); });
  it('one with time left goes on', () => expect(ranOut({ starts_in_ms: 0, left_ms: 12000 })).toBe(false));
  it('a new question never is, whatever its clock says', () => { expect(ranOut({ starts_in_ms: 1000, left_ms: 20000 })).toBe(false); expect(ranOut({ starts_in_ms: 2300, left_ms: 0 })).toBe(false); expect(ranOut({})).toBe(false); });
});

describe('a draft quiz (the same limits as share_create_quiz)', () => {
  it('a complete draft can be sent', () => expect(draftProblem(good())).toBeNull());
  it('needs a 3-80 character title', () => expect(draftProblem({ ...good(), title: ' Hi ' })).toBe('share_problem_title'));
  it('needs 5 to 10 questions', () => {
    const d = good();
    expect(draftProblem({ ...d, questions: d.questions.slice(0, 4) })).toBe('share_problem_count');
    expect(draftProblem({ ...d, questions: [...d.questions, ...d.questions, d.questions[0]] })).toBe('share_problem_count');
  });
  it('each question needs text, 2-4 filled choices and exactly one right answer', () => {
    const d = good();
    d.questions[2].body = '  ';
    expect(draftProblem(d)).toBe('share_problem_question');
    const e = good();
    e.questions[1].options[1].body = '';
    expect(draftProblem(e)).toBe('share_problem_option');
    const f = good();
    f.questions[0].options[1].correct = true;
    expect(draftProblem(f)).toBe('share_problem_right');
    const g = good();
    g.questions[0].options = [g.questions[0].options[0]];
    expect(draftProblem(g)).toBe('share_problem_options');
  });
  it('the payload is trimmed and in the server shape', () => {
    const d = good();
    d.title = '  Ada?  ';
    d.questions[0].options[0].body = ' Jollof ';
    const p = draftPayload(d);
    expect(p.p_title).toBe('Ada?');
    expect(p.p_questions[0].options[0]).toEqual({ body: 'Jollof', correct: true });
    expect(p.p_seconds).toBe(20);
  });
  it('a starter draft has the given title and no questions yet', () => {
    const s = starterDraft('How well do you know Ada?');
    expect(s.title).toBe('How well do you know Ada?');
    expect(s.questions).toHaveLength(0);
    expect(s.building).toBeNull();
  });
});

describe('the one box (a question, then each choice; the right one tapped)', () => {
  it('asks for the question first, then choices, and is full at four', () => {
    expect(boxStep(null)).toBe('question');
    expect(boxStep({ ...emptyBuilding(), body: 'My city?' })).toBe('choice');
    expect(boxStep({ ...emptyBuilding(), body: 'My city?', options: ['a', 'b', 'c', 'd'] })).toBe('full');
  });
  it('a question joins the list only with two choices and the right one picked', () => {
    const b = { ...emptyBuilding(), body: 'My city?', options: ['Lagos'] };
    expect(buildingProblem(b)).toBe('share_problem_options');
    b.options.push('Abuja');
    expect(buildingProblem(b)).toBe('share_problem_right');
    expect(buildingProblem({ ...b, right: 1 })).toBeNull();
    expect(toQuestion({ ...b, right: 1 })).toEqual({ body: 'My city?', options: [{ body: 'Lagos', correct: false }, { body: 'Abuja', correct: true }] });
  });
  it('an added question goes back into the box as it was, remembering its place', () => {
    const q = { body: 'My pet?', options: [{ body: 'Cat', correct: false }, { body: 'Dog', correct: true }] };
    expect(fromQuestion(q, 2)).toEqual({ body: 'My pet?', options: ['Cat', 'Dog'], right: 1, at: 2 });
  });
});

describe('the preview a maker plays', () => {
  it('has every question once, each with its choices and its right one', () => {
    const d = good();
    d.questions[3].options = [{ body: 'x', correct: false }, { body: 'y', correct: true }];
    const p = previewQuestions(d, () => 0.3);
    expect(p).toHaveLength(5);
    expect(new Set(p.map((q) => q.id)).size).toBe(5);
    const q4 = p.find((q) => q.id === 'q3')!;
    expect(q4.right).toBe('q3o1');
    expect(q4.options.map((o) => o.body).sort()).toEqual(['x', 'y']);
  });
});

describe('a guest name (as share_start)', () => {
  it('is tidied and 2-24 characters', () => {
    expect(tidyName('  Tunde   O ')).toBe('Tunde O');
    expect(nameOk('A')).toBe(false);
    expect(nameOk('Tunde O')).toBe(true);
    expect(nameOk('Chidinma Adaeze-Okonkwo!')).toBe(false);
    expect(nameOk('x'.repeat(25))).toBe(false);
    expect(nameOk("Ọlá D'Souza")).toBe(true);
  });
});

describe('small parts', () => {
  it('time reads as seconds', () => expect(formatMs(12345)).toBe('12.3s'));
  it('server errors map to messages, unknown ones to the generic one', () => {
    expect(errorKey('share_already_played')).toBe('share_err_played');
    expect(errorKey('boom')).toBe('share_err_generic');
    expect(errorKey(undefined)).toBe('share_err_generic');
  });
  it('only a start that got no answer is the connection', () => {
    expect(startRefusal({ name: 'AuthRetryableFetchError', status: 0 })).toBe('share_err_guest');
    expect(startRefusal({ status: 500, code: 'unexpected_failure' }, null)).toBe('share_err_generic');
    expect(startRefusal({ status: 500, code: 'unexpected_failure' }, 'Feature.unavailable')).toBe('region_blocked');
    expect(startRefusal({ status: 429, code: 'over_request_rate_limit' })).toBe('share_err_busy');
  });
  it('a link code has no look-alike letters', () => {
    expect(SHARE_CODE.test('ab3dkm9z')).toBe(true);
    expect(SHARE_CODE.test('ab0dkm9z')).toBe(false);
    expect(SHARE_CODE.test('abldkm9z')).toBe(false);
  });
});
