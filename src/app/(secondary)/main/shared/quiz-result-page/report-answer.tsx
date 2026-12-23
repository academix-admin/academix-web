'use client';

import { useState } from 'react';
import { ChoiceChips } from '@academix-admin/forms';
import { supabaseBrowser } from '@/lib/supabase/client';
import styles from './quiz-result-page.module.css';

/**
 * "Report this answer" (ACADEMIX_PLAN 5.4e rule 4): why, in one tap, and a few words (needed for
 * "Something else"). The server decides who may report (someone who answered it) and pauses a question
 * reported by 3 players in 7 days; a person decides the rest. Shown inside a dialog; draws its own
 * buttons. `poolsId` null means it was answered in practice.
 */

export const REPORT_REASONS = ['Report.wrong_answer', 'Report.two_answers', 'Report.out_of_date', 'Report.unclear', 'Report.other'] as const;
type Reason = (typeof REPORT_REASONS)[number];

export default function ReportAnswerForm({ questionsId, poolsId, questionText, lang, t, onDone, onCancel }: {
  questionsId: string;
  poolsId: string | null;
  questionText: string;
  lang: string;
  t: (key: string, vars?: Record<string, string>) => string;
  onDone: (status: string) => void;
  onCancel: () => void;
}) {
  const [reason, setReason] = useState<Reason | null>(null);
  const [note, setNote] = useState('');
  const [sending, setSending] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);

  const send = async () => {
    setProblem(null);
    if (!reason) { setProblem(t('ra_need_reason')); return; }
    if (reason === 'Report.other' && note.trim().length < 5) { setProblem(t('ra_need_note')); return; }
    setSending(true);
    const { data, error } = await supabaseBrowser.rpc('report_answer', {
      p_locale: lang, p_questions_id: questionsId, p_pool_id: poolsId, p_reason: reason, p_note: note.trim() || null,
    });
    setSending(false);
    const status = error ? 'error' : String(data?.status ?? 'error');
    if (status === 'Report.need_note') { setProblem(t('ra_need_note')); return; }
    if (status === 'Report.sent' || status === 'Report.already') { onDone(status); return; }
    setProblem(t(status === 'Report.too_many' ? 'ra_too_many' : status === 'Report.not_allowed' ? 'ra_not_allowed' : 'ra_failed'));
  };

  return (
    <form className={styles.report} onSubmit={(e) => { e.preventDefault(); void send(); }}>
      <h2 className={styles.reportTitle}>{t('ra_title')}</h2>
      <p className={styles.reportQ}>{questionText}</p>
      <ChoiceChips<Reason>
        label={t('ra_why')}
        options={REPORT_REASONS.map((r) => ({ value: r, label: t(`ra_${r.replace('Report.', '')}`) }))}
        value={reason}
        onChange={setReason}
        classNames={{ root: styles.reportChipsRoot, label: styles.reportLabel, group: styles.reportChips, chip: styles.reportChip, chipSelected: styles.reportChipOn }}
      />
      <label className={styles.reportBlock}>
        <span className={styles.reportLabel}>{reason === 'Report.other' ? t('ra_note') : t('ra_note_optional')}</span>
        <textarea className={styles.reportText} value={note} onChange={(e) => setNote(e.target.value)} rows={3} maxLength={300} placeholder={t('ra_note_hint')} />
      </label>
      <p className={styles.reportMeta}>{t('ra_how')}</p>
      {problem && <p className={styles.reportProblem} role="alert">{problem}</p>}
      <div className={styles.reportActions}>
        <button type="button" className={styles.reportQuiet} onClick={onCancel}>{t('cancel_text')}</button>
        <button type="submit" className={styles.reportSend} disabled={sending}>{sending ? t('ra_sending') : t('ra_send')}</button>
      </div>
    </form>
  );
}
