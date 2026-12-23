'use client';

import { TextInput } from '@academix-admin/forms';
import { SHARE_MIN_QUESTIONS, SHARE_MAX_QUESTIONS, draftProblem, type DraftQuiz } from '@/lib/share/share-rules';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import styles from './group/try.module.css';

/**
 * The plain question cards used by the no-account pages (/try/group, /try/quiz): a title, 5 to 10
 * questions, 2 to 4 answers each, the right one marked. `toDraft` turns them into the shared quiz's draft
 * and says what is missing first.
 */

export type CardQ = { body: string; options: string[]; right: number | null };
export const blankCard = (): CardQ => ({ body: '', options: ['', '', ''], right: null });
export const startCards = () => Array.from({ length: SHARE_MIN_QUESTIONS }, blankCard);

export function toDraft(title: string, questions: CardQ[]): { draft: DraftQuiz; problem: string | null } {
  const filled = questions.filter((q) => q.body.trim());
  const draft: DraftQuiz = {
    title: title.trim(), seconds: 20,
    questions: filled.map((q) => ({ body: q.body.trim(), options: q.options.map((o, k) => ({ body: o.trim(), correct: k === q.right })).filter((o) => o.body) })),
  };
  if (filled.some((q) => q.right === null || !q.options[q.right]?.trim())) return { draft, problem: 'tg_pick_right' };
  return { draft, problem: draftProblem(draft) };
}

export default function QuizCards({ title, setTitle, questions, setQuestions, busy, problem, submitLabel, onSubmit, t, ideas }: {
  title: string; setTitle: (v: string) => void;
  questions: CardQ[]; setQuestions: (f: (qs: CardQ[]) => CardQ[]) => void;
  busy: boolean; problem: string | null; submitLabel: string; onSubmit: () => void;
  t: (k: string, v?: Record<string, string>) => string;
  ideas?: string[];
}) {
  const setQ = (i: number, patch: Partial<CardQ>) => setQuestions((qs) => qs.map((q, j) => (j === i ? { ...q, ...patch } : q)));
  const setOpt = (i: number, oi: number, v: string) => setQuestions((qs) => qs.map((q, j) => (j === i ? { ...q, options: q.options.map((o, k) => (k === oi ? v : o)) } : q)));
  return (
    <form className={styles.builder} onSubmit={(e) => { e.preventDefault(); onSubmit(); }}>
      <TextInput id="tg-title" name="tg-title" label={t('tg_quiz_title')} value={title} onChange={setTitle} maxLength={80} classNames={authFieldClasses('default')} />
      {questions.map((q, i) => (
        <fieldset key={i} className={styles.q}>
          <legend className={styles.qLabel}>{t('tg_question_n', { n: String(i + 1) })}</legend>
          <input className={styles.input} value={q.body} onChange={(e) => setQ(i, { body: e.target.value })} maxLength={160}
            placeholder={ideas?.[i] ?? t('tg_question_hint')} />
          {q.options.map((o, oi) => (
            <div key={oi} className={styles.optRow}>
              <input className={styles.input} value={o} onChange={(e) => setOpt(i, oi, e.target.value)} maxLength={80} placeholder={t('tg_option_n', { n: String(oi + 1) })} />
              <button type="button" className={q.right === oi ? `${styles.right} ${styles.rightOn}` : styles.right} aria-pressed={q.right === oi} onClick={() => setQ(i, { right: oi })}>
                {q.right === oi ? t('aq2_is_right') : t('aq2_mark_right')}
              </button>
            </div>
          ))}
          {q.options.length < 4 && <button type="button" className={styles.link2} onClick={() => setQ(i, { options: [...q.options, ''] })}>{t('aq2_add_option')}</button>}
        </fieldset>
      ))}
      {questions.length < SHARE_MAX_QUESTIONS && (
        <button type="button" className={styles.link2} onClick={() => setQuestions((qs) => [...qs, blankCard()])}>{t('tg_add_question')}</button>
      )}
      {problem && <p className={styles.problem} role="alert">{problem}</p>}
      <button type="submit" className={styles.primary} disabled={busy}>{busy ? t('aq2_sending') : submitLabel}</button>
    </form>
  );
}
