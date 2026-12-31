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
/** `note`: why the answer is right (the quiz feed shows it once answered). Optional. */
export type DraftQuestion = { body: string; options: DraftOption[]; note?: string };
/**
 * The question being typed in the maker's one box (store-manager's "one box" rule: no page of fields).
 * The box asks for the question, then each choice; the right one is a tap on its chip. `at` is the
 * list position when an added question was taken back into the box to edit.
 */
export type Building = { body: string; options: string[]; right: number | null; at: number | null; note?: string };
export type DraftQuiz = { title: string; seconds: number; questions: DraftQuestion[]; building?: Building | null };

/** Why a draft can't be sent yet: the first problem only, as an i18n key, or null when it can. */
export function draftProblem(d: DraftQuiz, min = SHARE_MIN_QUESTIONS): string | null {
  const title = d.title.trim();
  if (title.length < 3 || title.length > 80) return 'share_problem_title';
  if (d.questions.length < min || d.questions.length > SHARE_MAX_QUESTIONS) return 'share_problem_count';
  for (const q of d.questions) {
    const body = q.body.trim();
    if (body.length < 1 || body.length > 160) return 'share_problem_question';
    if (q.options.length < SHARE_MIN_OPTIONS || q.options.length > SHARE_MAX_OPTIONS) return 'share_problem_options';
    if (q.options.some((o) => o.body.trim().length < 1 || o.body.trim().length > 80)) return 'share_problem_option';
    if (q.options.filter((o) => o.correct).length !== 1) return 'share_problem_right';
  }
  return null;
}

export const emptyBuilding = (): Building => ({ body: '', options: [], right: null, at: null });

/** What the one box is asking for now. */
export function boxStep(b: Building | null | undefined): 'question' | 'choice' | 'full' {
  if (!b || !b.body.trim()) return 'question';
  return b.options.length >= SHARE_MAX_OPTIONS ? 'full' : 'choice';
}

/** Why the question in the box can't be added yet (an i18n key), or null when it can. */
export function buildingProblem(b: Building): string | null {
  if (!b.body.trim() || b.body.trim().length > 160) return 'share_problem_question';
  if (b.options.length < SHARE_MIN_OPTIONS) return 'share_problem_options';
  if (b.right === null || b.right < 0 || b.right >= b.options.length) return 'share_problem_right';
  return null;
}

export function toQuestion(b: Building): DraftQuestion {
  return { body: b.body.trim(), options: b.options.map((o, i) => ({ body: o.trim(), correct: i === b.right })), ...(b.note?.trim() ? { note: b.note.trim() } : {}) };
}

export function fromQuestion(q: DraftQuestion, at: number): Building {
  const right = q.options.findIndex((o) => o.correct);
  return { body: q.body, options: q.options.map((o) => o.body), right: right < 0 ? null : right, at, ...(q.note ? { note: q.note } : {}) };
}

/** The payload share_create_quiz takes. */
export function draftPayload(d: DraftQuiz) {
  return {
    p_title: d.title.trim(),
    p_seconds: d.seconds,
    p_questions: d.questions.map((q) => ({
      body: q.body.trim(),
      options: q.options.map((o) => ({ body: o.body.trim(), correct: o.correct })),
      ...(q.note ? { note: q.note } : {}),
    })),
  };
}

/** A starting quiz: a title ("How well do you know Ada?", translated by the caller), no questions yet. */
export function starterDraft(title: string): DraftQuiz {
  return {
    title,
    seconds: 20,
    questions: [],
    building: null,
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
  share_sign_up_to_continue: 'tg_next_needs_account',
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

/**
 * Why a guest could not start, as an i18n key. Only a request that got no answer is the connection: "check your
 * connection" for a refusal sent someone in Rwanda looking for a fault that was ours (28 Dec). `gate` is the
 * country check's answer, null when the country is fine.
 */
export function startRefusal(error: { name?: string; status?: number; code?: string } | null | undefined, gate?: string | null): string {
  if (error?.status === 429 || /rate_limit/.test(String(error?.code ?? ''))) return 'share_err_busy';
  if (gate) return 'region_blocked';
  return !error?.status ? 'share_err_guest' : 'share_err_generic';
}

/** Coming back to a quiz left half-way: the question they left has no time worth having, so it is passed over and not opened on "Time's up". */
export function ranOut(step: { starts_in_ms?: number; left_ms?: number }): boolean {
  return step.left_ms !== undefined && !step.starts_in_ms && step.left_ms < 2000;
}

/** The text that goes with a shared link. */
export function shareText(title: string, url: string): string {
  return `${title} Take my quiz: ${url}`;
}
