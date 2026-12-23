'use client';

import { useCallback, useEffect, useState } from 'react';
import { useDemandState } from '@academix-admin/state-stack';
import { useDialog } from '@academix-admin/dialog-viewer';
import { useLanguage } from '@/context/LanguageContext';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useUserData } from '@/lib/stacks/user-stack';
import { dialogLayout } from '@/styles/dialog-layout';
import ReportAnswerForm from './report-answer';
import styles from './quiz-result-page.module.css';

/**
 * Questions and answers after a finished game (ACADEMIX_PLAN 5.4e rule 1: "players see the explanation
 * after the quiz, so every game teaches"): each question in the order it was asked, what you answered,
 * the right answer, why, and where that comes from. Wrong and missed ones open; right ones fold.
 * Rule 4: each can be reported; one found wrong says it was taken out, and what Academix paid you when
 * the game was worked out again without it. `quiz_review` answers only members, only once the game is
 * completed; anything else draws nothing.
 */

type ReviewOption = { options_id: string; options_identity: string; options_unit?: string | null; correct: boolean; chosen: boolean };
type ReviewQuestion = {
  pools_question_id: string;
  questions_id: string;
  questions_text: string;
  questions_image?: string | null;
  question_type_local_identity: string;
  your_status: string | null;
  your_text: string | null;
  options: ReviewOption[];
  explanation: string | null;
  source: string | null;
  reported?: boolean;
  pulled?: boolean;
};
type Review = { questions: ReviewQuestion[]; corrections: { amount: number }[] };

const TYPED = new Set(['QuestionType.slider', 'QuestionType.fill_gap']);
const isLink = (s: string) => /^https?:\/\/\S+$/i.test(s.trim());

export function QuizReview({ poolsId }: { poolsId: string }) {
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const key = `quiz-review:${poolsId}`;
  const [review, demand, setReview] = useDemandState<Review | null>(null, { key, scope: 'secondary_flow', deps: [key, lang] });
  const reportDialog = useDialog();
  const [thanks, setThanks] = useState<string | null>(null);

  const load = useCallback(() => {
    if (!userData || !poolsId) return;
    demand(async ({ set }) => {
      const { data, error } = await supabaseBrowser.rpc('quiz_review', { p_locale: lang, p_pool_id: poolsId });
      if (error || data?.status !== 'Review.ready') return;
      set({ questions: (data.questions ?? []) as ReviewQuestion[], corrections: (data.corrections ?? []) as { amount: number }[] });
    });
  }, [userData, poolsId, lang, demand]);
  useEffect(() => { load(); }, [load]);

  const list = review?.questions ?? [];
  if (list.length === 0) return null;

  const answerText = (q: ReviewQuestion, which: 'chosen' | 'correct') => {
    const unit = (o: ReviewOption) => (o.options_unit ? ` ${o.options_unit}` : '');
    if (which === 'chosen' && TYPED.has(q.question_type_local_identity)) return q.your_text ?? '';
    return q.options.filter((o) => o[which]).map((o) => `${o.options_identity}${TYPED.has(q.question_type_local_identity) ? unit(o) : ''}`).join(', ');
  };

  const openReport = (q: ReviewQuestion) => {
    setThanks(null);
    reportDialog.open(
      <ReportAnswerForm questionsId={q.questions_id} poolsId={poolsId} questionText={q.questions_text} lang={lang} t={t}
        onCancel={() => reportDialog.close()}
        onDone={(status) => {
          reportDialog.close();
          setThanks(status === 'Report.already' ? t('ra_already') : t('ra_sent'));
          setReview((prev) => prev ? { ...prev, questions: prev.questions.map((x) => x.questions_id === q.questions_id ? { ...x, reported: true } : x) } : prev);
        }} />,
    );
  };

  const paid = (review?.corrections ?? []).reduce((s, c) => s + Number(c.amount || 0), 0);

  return (
    <section aria-labelledby="qr-review" className={styles.everyone}>
      <h2 id="qr-review" className={styles.h2}>{t('qv_title')}</h2>
      <p className={styles.note}>{t('qv_lead')}</p>
      {paid > 0 && <p className={styles.corrected} role="status">{t('ra_paid', { coins: Math.round(paid).toLocaleString(lang) })}</p>}
      {thanks && <p className={styles.reportThanks} role="status">{thanks}</p>}
      <ol className={styles.review}>
        {list.map((q, i) => {
          const right = q.your_status === 'Question.completed';
          const missed = !q.your_status || (!right && !answerText(q, 'chosen'));
          const mine = answerText(q, 'chosen');
          const correct = answerText(q, 'correct');
          return (
            <li key={q.pools_question_id} className={styles.reviewItem}>
              <details open={!right || q.pulled}>
                <summary className={styles.reviewHead}>
                  <span className={styles.reviewNo}>{i + 1}</span>
                  <span className={styles.reviewQ}>{q.questions_text}</span>
                  <span className={q.pulled ? styles.verdict : right ? `${styles.verdict} ${styles.verdictRight}` : missed ? styles.verdict : `${styles.verdict} ${styles.verdictWrong}`}>
                    {q.pulled ? t('ra_pulled_chip') : right ? t('qv_right') : missed ? t('qv_missed') : t('qv_wrong')}
                  </span>
                </summary>
                <div className={styles.reviewBody}>
                  {q.pulled && <p className={styles.pulled}>{t('ra_pulled')}</p>}
                  {q.question_type_local_identity === 'QuestionType.reverse' && <p className={styles.reviewMeta}>{t('qp_pick_wrong')}</p>}
                  {!missed && !right && <p className={styles.reviewLine}><span>{t('qv_yours')}</span> {mine}</p>}
                  {!q.pulled && <p className={styles.reviewLine}><span>{right ? t('qv_yours') : t('qv_answer')}</span> <strong>{correct}</strong></p>}
                  {!q.pulled && (q.explanation ? (
                    <p className={styles.why}>{q.explanation}</p>
                  ) : (
                    <p className={styles.reviewMeta}>{t('qv_no_explanation')}</p>
                  ))}
                  {!q.pulled && q.source && (
                    <p className={styles.reviewMeta}>
                      {t('qv_source')}{' '}
                      {isLink(q.source)
                        ? <a href={q.source.trim()} target="_blank" rel="noopener noreferrer nofollow" className={styles.sourceLink}>{q.source.trim().replace(/^https?:\/\//i, '')}</a>
                        : q.source}
                    </p>
                  )}
                  {!q.pulled && (q.reported
                    ? <p className={styles.reviewMeta}>{t('ra_reported')}</p>
                    : <button type="button" className={styles.reportLink} onClick={() => openReport(q)}>{t('ra_open')}</button>)}
                </div>
              </details>
            </li>
          );
        })}
      </ol>
      <reportDialog.DialogViewer
        historyRoute="report-answer"
        buttons={[]}
        showCancel={false}
        closeOnBackdrop
        layoutProp={{ ...dialogLayout, margin: '16px', maxWidth: '460px', borderRadius: '16px' }}
      />
    </section>
  );
}
