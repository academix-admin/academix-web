'use client';

import { useCallback, useEffect, useState } from 'react';
import { useNav, useNavTitle, Scaffold } from '@academix-admin/navigation-stack';
import { Header } from '@academix-admin/header';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import ShareQuestion from '@/components/ShareQuestion/ShareQuestion';
import { useUserData } from '@/lib/stacks/user-stack';
import { useShareDraft } from '@/lib/stacks/share-stack';
import { previewQuestions, starterDraft } from '@/lib/share/share-rules';
import cols from '@/styles/page-columns.module.css';
import actions from '@/styles/actions.module.css';
import styles from './share-preview.module.css';

/**
 * The maker plays their own draft before publishing (share loop S3): the same question screen players
 * get, shuffled the same way and against the same clock, then the score and every question with its
 * right answer next to what was picked, so a wrong mark or a typo shows up now. It runs on this device
 * only: nothing is sent, nothing reaches the board. The draft is read from its hook, not pushed.
 */
export default function SharePreview() {
  const { theme } = useTheme();
  const { t } = useLanguage();
  const nav = useNav();
  useNavTitle(t('share_preview_title'));
  const { userData } = useUserData();
  const { draft } = useShareDraft(userData?.usersId ?? null, starterDraft('', []));

  const [index, setIndex] = useState(0);
  const [picked, setPicked] = useState<Record<string, string | null>>({});
  const [deadline, setDeadline] = useState<number | null>(null);
  // Shuffled once per draft (and again on "Try again"), as each player gets their own order.
  const [questions, setQuestions] = useState(() => previewQuestions(draft));
  useEffect(() => { setQuestions(previewQuestions(draft)); setIndex(0); setPicked({}); }, [draft]);
  const done = index >= questions.length && questions.length > 0;

  useEffect(() => {
    setDeadline(done || questions.length === 0 ? null : Date.now() + draft.seconds * 1000);
  }, [index, done, questions, draft.seconds]);

  const answer = useCallback((optionId: string | null) => {
    const q = questions[index];
    if (!q) return;
    setPicked((p) => ({ ...p, [q.id]: optionId }));
    setIndex((i) => i + 1);
  }, [questions, index]);

  useEffect(() => {
    if (deadline === null) return;
    const timer = window.setTimeout(() => answer(null), Math.max(0, deadline - Date.now()));
    return () => window.clearTimeout(timer);
  }, [deadline, answer]);

  const again = () => { setQuestions(previewQuestions(draft)); setIndex(0); setPicked({}); };
  const score = questions.filter((q) => picked[q.id] === q.right).length;
  const q = questions[index];

  return (
    <Scaffold
      bodyClassName={styles.body}
      appBar={<div className={cols.appBar}><Header title={t('share_preview_title')} theme={theme} onBack={() => nav.pop()} position="static" /></div>}
    >
      <div className={styles.content}>
        <p className={styles.note}>{t('share_preview_note')}</p>
        {!done && q && (
          <ShareQuestion
            index={index}
            total={questions.length}
            body={q.body || '…'}
            options={q.options.map((o) => ({ id: o.id, body: o.body || '…' }))}
            seconds={draft.seconds}
            deadline={deadline}
            busy={false}
            onAnswer={answer}
          />
        )}
        {done && (
          <section className={styles.result} aria-live="polite">
            <p className={styles.score}>{t('share_result_title', { c: score, n: questions.length })}</p>
            <ol className={styles.review}>
              {questions.map((item) => (
                <li key={item.id}>
                  <p className={styles.reviewQ}>{item.body}</p>
                  <ul>
                    {item.options.map((o) => (
                      <li key={o.id} className={o.id === item.right ? styles.right : o.id === picked[item.id] ? styles.wrong : undefined}>
                        {o.body}{o.id === picked[item.id] ? ` (${t('share_your_answer')})` : ''}
                      </li>
                    ))}
                    {picked[item.id] === null && <li className={styles.wrong}>{t('share_no_answer')}</li>}
                  </ul>
                </li>
              ))}
            </ol>
            <div className={styles.row2}>
              <button type="button" className={actions.primary} onClick={() => nav.pop()}>{t('share_back_to_edit')}</button>
              <button type="button" className={actions.secondary} onClick={again}>{t('share_preview_again')}</button>
            </div>
          </section>
        )}
      </div>
    </Scaffold>
  );
}
