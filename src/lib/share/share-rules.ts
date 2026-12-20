/**
 * The share loop's rules (ACADEMIX_PLAN Part VIII §10): the same limits the server enforces in
 * share_create_quiz / share_start, so a person is told before sending, and the wording of its errors.
 * The app's `share_rules.dart` is the same list.
 */

export const SHARE_MIN_QUESTIONS = 5;
export const SHARE_MAX_QUESTIONS = 10;
export const SHARE_MIN_OPTIONS = 2;
export const SHARE_MAX_OPTIONS = 4;
export const SHARE_SECONDS = [10, 20, 30] as const;
export const SHARE_CODE = /^[a-hj-km-np-z2-9]{8}$/;

export type DraftOption = { body: string; correct: boolean };
export type DraftQuestion = { body: string; options: DraftOption[] };
export type DraftQuiz = { title: string; seconds: number; questions: DraftQuestion[] };

/** Why a draft can't be sent yet: the first problem only, as an i18n key, or null when it can. */
export function draftProblem(d: DraftQuiz): string | null {
  const title = d.title.trim();
  if (title.length < 3 || title.length > 80) return 'share_problem_title';
  if (d.questions.length < SHARE_MIN_QUESTIONS || d.questions.length > SHARE_MAX_QUESTIONS) return 'share_problem_count';
  for (const q of d.questions) {
    const body = q.body.trim();
    if (body.length < 1 || body.length > 160) return 'share_problem_question';
    if (q.options.length < SHARE_MIN_OPTIONS || q.options.length > SHARE_MAX_OPTIONS) return 'share_problem_options';
    if (q.options.some((o) => o.body.trim().length < 1 || o.body.trim().length > 80)) return 'share_problem_option';
    if (q.options.filter((o) => o.correct).length !== 1) return 'share_problem_right';
  }
  return null;
}

/** The payload share_create_quiz takes. */
export function draftPayload(d: DraftQuiz) {
  return {
    p_title: d.title.trim(),
    p_seconds: d.seconds,
    p_questions: d.questions.map((q) => ({
      body: q.body.trim(),
      options: q.options.map((o) => ({ body: o.body.trim(), correct: o.correct })),
    })),
  };
}

/** A starting quiz: a title ("How well do you know Ada?", translated by the caller) and five questions. */
export function starterDraft(title: string, prompts: string[]): DraftQuiz {
  return {
    title,
    seconds: 20,
    questions: prompts.slice(0, SHARE_MIN_QUESTIONS).map((body) => ({
      body,
      options: [{ body: '', correct: true }, { body: '', correct: false }, { body: '', correct: false }],
    })),
  };
}

/** A draft as players will get it: questions and choices shuffled, the right choice remembered. */
export type PreviewQuestion = { id: string; body: string; options: { id: string; body: string }[]; right: string };
export function previewQuestions(d: DraftQuiz, random: () => number = Math.random): PreviewQuestion[] {
  const shuffle = <T,>(items: T[]): T[] => {
    const a = [...items];
    for (let i = a.length - 1; i > 0; i--) {
      const j = Math.floor(random() * (i + 1));
      [a[i], a[j]] = [a[j], a[i]];
    }
    return a;
  };
  return shuffle(d.questions.map((q, qi) => ({
    id: `q${qi}`,
    body: q.body.trim(),
    options: shuffle(q.options.map((o, oi) => ({ id: `q${qi}o${oi}`, body: o.body.trim() }))),
    right: `q${qi}o${Math.max(0, q.options.findIndex((o) => o.correct))}`,
  })));
}

/** A guest's display name: 2-24 letters, digits, spaces and . _ ' - (as share_start). */
export function tidyName(name: string): string {
  return name.trim().replace(/\s+/g, ' ');
}
export function nameOk(name: string): boolean {
  const n = tidyName(name);
  return n.length >= 2 && n.length <= 24 && /^[\p{L}\p{N} ._'-]+$/u.test(n);
}

/** Seconds with one decimal: 12345 ms -> "12.3s". */
export function formatMs(ms: number): string {
  return `${(Math.max(0, ms) / 1000).toFixed(1)}s`;
}

/** The server's error codes, as i18n keys; anything else is the generic error. */
const ERRORS: Record<string, string> = {
  share_sign_up_required: 'share_err_sign_up',
  share_invalid_quiz: 'share_err_invalid',
  share_quiz_limit: 'share_err_limit',
  share_not_found: 'share_err_not_found',
  share_closed: 'share_err_closed',
  share_own_quiz: 'share_err_own',
  share_already_played: 'share_err_played',
  share_name_invalid: 'share_err_name',
  share_bad_answer: 'share_err_generic',
  share_not_owner: 'share_err_generic',
  share_review_locked: 'share_err_review',
  share_claim_invalid: 'share_err_claim',
};
export function errorKey(message: string | null | undefined): string {
  return (message && ERRORS[message]) || 'share_err_generic';
}

/** The text that goes with a shared link. */
export function shareText(title: string, url: string): string {
  return `${title} Take my quiz: ${url}`;
}
