'use client';

import { useState } from 'react';
import { useToast } from '@academix-admin/toast';
import { useNav, useNavTitle, usePageLifecycle, Scaffold } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { TextInput, ChoiceChips } from '@academix-admin/forms';
import { useDialog } from '@academix-admin/dialog-viewer';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import cols from '@/styles/page-columns.module.css';
import actions from '@/styles/actions.module.css';
import { dialogLayout } from '@/styles/dialog-layout';
import { SHARE_SECONDS, shareText } from '@/lib/share/share-rules';
import { quizUrl, type MyShareQuiz } from '@/lib/share/share-service';
import { useShareMakerModel } from './useShareMakerModel';
import styles from './share-maker.module.css';

const PROMPTS = ['share_prompt_1', 'share_prompt_2', 'share_prompt_3', 'share_prompt_4', 'share_prompt_5', 'share_prompt_6', 'share_prompt_7', 'share_prompt_8', 'share_prompt_9', 'share_prompt_10'];

/**
 * Make a quiz about yourself (share loop S3): a title, 5-10 questions with 2-4 choices, the right one
 * picked, and a time per question. Publishing gives the link to share; the person's quizzes are listed
 * under it with their plays, and each can be closed (players can then see the answers).
 *
 * Built from the kit: forms' TextInput (with counters) and ChoiceChips (the time, and which choice is
 * right: a real radio group, one tab stop), dialog-viewer to confirm closing, toast for "copied".
 */
export default function ShareMaker() {
  const { theme } = useTheme();
  const { t } = useLanguage();
  const nav = useNav();
  const toast = useToast();
  useNavTitle(t('share_maker_title'));
  const m = useShareMakerModel(
    PROMPTS.map((k) => t(k)),
    (name) => (name ? t('share_default_title', { name }) : t('share_default_title_plain')),
  );
  // Coming back to this page (it stays mounted under pushed pages) re-reads the plays: no polling.
  usePageLifecycle(nav, { onResume: () => m.reloadMine() }, [m.reloadMine]);
  const closeDialog = useDialog();
  const [closing, setClosing] = useState<MyShareQuiz | null>(null);
  const [closeBusy, setCloseBusy] = useState(false);

  const copy = async (code: string) => {
    try {
      await navigator.clipboard.writeText(quizUrl(code));
      toast.show({ id: 'share-copied', tone: 'success', message: t('share_copied') });
    } catch { /* no clipboard */ }
  };

  const field = authFieldClasses('default');
  const chips = { root: styles.chipsRoot, label: styles.label, group: styles.chips, chip: styles.chip, chipSelected: styles.chipOn };

  return (
    <Scaffold
      bodyClassName={styles.body}
      appBar={<div className={cols.appBar}><Header title={t('share_maker_title')} theme={theme} onBack={() => nav.pop()} position="static" /></div>}
    >
      <div className={styles.content}>
        {m.made ? (
          <section className={styles.made} aria-live="polite">
            <h2 className={styles.h2}>{t('share_made_title')}</h2>
            <p className={styles.muted}>{m.made.title}</p>
            <p className={styles.link}>{quizUrl(m.made.code)}</p>
            <div className={styles.row2}>
              <button type="button" className={actions.primary} onClick={() => copy(m.made!.code)}>{t('share_copy_link')}</button>
              <a className={actions.secondary} href={`https://wa.me/?text=${encodeURIComponent(shareText(m.made.title, quizUrl(m.made.code)))}`} target="_blank" rel="noopener noreferrer">{t('share_whatsapp')}</a>
            </div>
            <div className={styles.row2}>
              <a className={actions.link} href={`/q/${m.made.code}`} target="_blank" rel="noopener noreferrer">{t('share_open_quiz')}</a>
              <button type="button" className={actions.link} onClick={m.startAnother}>{t('share_make_another')}</button>
            </div>
          </section>
        ) : (
          <form className={styles.form} onSubmit={(e) => { e.preventDefault(); void m.publish(); }}>
            <p className={styles.muted}>{t('share_maker_intro')}</p>
            <TextInput
              id="share-title"
              name="share-title"
              label={t('share_title_label')}
              value={m.draft.title}
              onChange={(v) => m.setTitle(v)}
              maxLength={80}
              counter
              classNames={field}
            />
            <ChoiceChips<number>
              label={t('share_seconds_label')}
              options={SHARE_SECONDS.map((s) => ({ value: s, label: t('share_seconds_each', { s }) }))}
              value={m.draft.seconds}
              onChange={m.setSeconds}
              classNames={chips}
            />

            <ol className={styles.questions}>
              {m.draft.questions.map((q, qi) => (
                <li key={qi} className={styles.question}>
                  <div className={styles.qHead}>
                    <span className={styles.label}>{t('share_question_n', { n: qi + 1 })}</span>
                    {m.canRemoveQuestion && (
                      <button type="button" className={actions.link} onClick={() => m.removeQuestion(qi)}>{t('share_remove')}</button>
                    )}
                  </div>
                  <TextInput
                    id={`q-${qi}`}
                    name={`q-${qi}`}
                    label={t('share_question_n', { n: qi + 1 })}
                    value={q.body}
                    onChange={(v) => m.setQuestion(qi, v)}
                    maxLength={160}
                    classNames={{ ...field, label: styles.srOnly }}
                  />
                  {q.options.map((o, oi) => (
                    <div key={oi} className={styles.option}>
                      <TextInput
                        id={`q-${qi}-o-${oi}`}
                        name={`q-${qi}-o-${oi}`}
                        label={t('share_choice_n', { n: oi + 1 })}
                        hint={t('share_choice_n', { n: oi + 1 })}
                        value={o.body}
                        onChange={(v) => m.setOption(qi, oi, v)}
                        maxLength={80}
                        classNames={{ ...field, root: `${field.root ?? ''} ${styles.optionField}`, label: styles.srOnly }}
                      />
                      {m.canRemoveOption(qi) && (
                        <button type="button" className={styles.x} aria-label={`${t('share_remove')}: ${t('share_choice_n', { n: oi + 1 })}`} onClick={() => m.removeOption(qi, oi)}>×</button>
                      )}
                    </div>
                  ))}
                  {m.canAddOption(qi) && (
                    <button type="button" className={`${actions.link} ${styles.addChoice}`} onClick={() => m.addOption(qi)}>{t('share_add_choice')}</button>
                  )}
                  <ChoiceChips<number>
                    label={t('share_right_answer')}
                    options={q.options.map((o, oi) => ({ value: oi, label: o.body.trim() || t('share_choice_n', { n: oi + 1 }) }))}
                    value={q.options.findIndex((o) => o.correct)}
                    onChange={(oi) => m.markRight(qi, oi)}
                    classNames={chips}
                  />
                </li>
              ))}
            </ol>
            {m.canAddQuestion && (
              <button type="button" className={actions.secondary} onClick={m.addQuestion}>{t('share_add_question')}</button>
            )}
            {(m.error || m.problem) && <p className={m.error ? styles.error : styles.hint} role={m.error ? 'alert' : undefined}>{t(m.error ?? m.problem!)}</p>}
            <button type="button" className={actions.secondary} disabled={!!m.problem || m.busy} onClick={() => nav.push('share_preview')}>
              {t('share_try_first')}
            </button>
            <button type="submit" className={actions.primary} disabled={!!m.problem || m.busy}>
              {m.busy ? <span className={actions.spinner} aria-hidden="true" /> : t('share_publish')}
            </button>
          </form>
        )}

        <section className={styles.mine} aria-labelledby="share-mine">
          <h2 id="share-mine" className={styles.h2}>{t('share_my_quizzes')}</h2>
          {(m.mine.data ?? []).length === 0 ? (
            <p className={styles.muted}>{m.mine.loading ? t('share_loading') : t('share_my_quizzes_empty')}</p>
          ) : (
            <ul className={styles.mineList}>
              {m.mine.data!.map((q) => (
                <li key={q.quiz_id} className={styles.mineRow}>
                  <div className={styles.mineText}>
                    <a className={styles.mineTitle} href={`/q/${q.code}`} target="_blank" rel="noopener noreferrer">{q.title}</a>
                    <p className={styles.muted}>{t('share_played_count', { n: q.plays })}{q.status === 'closed' ? ` · ${t('share_closed')}` : ''}</p>
                  </div>
                  <button type="button" className={actions.link} onClick={() => copy(q.code)}>{t('share_copy_link')}</button>
                  {q.status === 'open' && (
                    <button type="button" className={actions.link} onClick={() => { setClosing(q); closeDialog.open(); }}>{t('share_close')}</button>
                  )}
                </li>
              ))}
            </ul>
          )}
        </section>
      </div>

      <closeDialog.DialogViewer
        title={t('share_close_title')}
        message={closing ? t('share_close_body', { title: closing.title }) : ''}
        buttons={[
          { text: t('cancel_text'), variant: 'secondary', onClick: () => closeDialog.close() },
          {
            text: t('share_close'), variant: 'danger', loading: closeBusy,
            onClick: async () => {
              if (!closing) return;
              setCloseBusy(true);
              await m.close(closing.quiz_id);
              setCloseBusy(false);
              closeDialog.close();
            },
          },
        ]}
        showCancel={false}
        closeOnBackdrop
        historyRoute="share-close"
        layoutProp={{ ...dialogLayout, margin: '16px', maxWidth: '420px', borderRadius: '16px' }}
      />
    </Scaffold>
  );
}
