'use client';

import { useEffect, useState } from 'react';
import { useLanguage } from '@/context/LanguageContext';
import styles from './ShareQuestion.module.css';

/**
 * One question of a quiz about someone, as a player sees it (share loop): "Question 2 of 5", the clock
 * (red in the last 5 seconds) with a draining bar, the question, and big answer buttons. The shared
 * quiz page and the maker's preview both draw this, so the preview is exactly what players get.
 */
export default function ShareQuestion({
  index, total, body, options, seconds, deadline, busy, onAnswer,
}: {
  index: number;
  total: number;
  body: string;
  options: { id: string; body: string }[];
  seconds: number;
  /** When the clock runs out (Date.now() ms); the caller sends "no answer" then. */
  deadline: number | null;
  busy: boolean;
  onAnswer: (optionId: string) => void;
}) {
  const { t } = useLanguage();
  const [left, setLeft] = useState(seconds);
  useEffect(() => {
    const tick = () => setLeft(Math.max(0, Math.ceil(((deadline ?? Date.now()) - Date.now()) / 1000)));
    tick();
    const id = window.setInterval(tick, 250);
    return () => window.clearInterval(id);
  }, [deadline]);

  return (
    <section className={styles.question} aria-live="polite">
      <div className={styles.top}>
        <p className={styles.count}>{t('share_question_of', { i: index + 1, n: total })}</p>
        <p className={left <= 5 ? styles.clockLow : styles.clock} aria-label={t('share_time_left', { s: left })}>{left}s</p>
      </div>
      <div className={styles.bar} aria-hidden="true">
        <span key={`${index}-${deadline}`} style={{ animationDuration: `${seconds}s` }} />
      </div>
      <h2 className={styles.body}>{body}</h2>
      <div className={styles.options}>
        {options.map((o) => (
          <button key={o.id} type="button" className={styles.option} disabled={busy} onClick={() => onAnswer(o.id)}>
            {o.body}
          </button>
        ))}
      </div>
    </section>
  );
}
