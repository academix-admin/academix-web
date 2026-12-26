'use client';

import { useEffect, useRef, useState } from 'react';
import { useLanguage } from '@/context/LanguageContext';
import { CheckIcon, CloseIcon } from '@/components/Icons/Icons';
import { feedSound } from '@/lib/feed/feed-sound';
import type { useSharePlayModel } from '@/app/(public)/q/[code]/useSharePlayModel';
import type { FeedAnswer } from '@/lib/feed/feed-rules';
import type { ShareStep } from '@/lib/share/share-service';
import Burst from '../quiz-feed/burst';
import styles from '../quiz-feed/quiz-feed.module.css';

/** How long a marked answer stays before the next question. */
const SHOW_MS = 900;
type Model = ReturnType<typeof useSharePlayModel>;

/**
 * A whole quiz, question by question, on the feed's card. `answers`: a feed quiz is marked in the tap. null: a challenge between
 * friends keeps its answers until it closes, so a tap is only taken, and the bar shows how far along you are.
 */
export function useQuizRound({ m, answers, visible }: { m: Model; answers: FeedAnswer[] | null; visible: boolean }) {
  const [marked, setMarked] = useState<{ step: ShareStep; option: string } | null>(null);   // the answer just given, on show
  const [log, setLog] = useState<Record<number, boolean | null>>({});
  const answerOf = (id: string) => answers?.find((a) => a.id === id)?.correct;
  const step = marked?.step ?? (m.play.phase === 'playing' ? m.play.step : null);
  const right = Object.values(log).filter(Boolean).length;
  useEffect(() => { if (visible && step) feedSound.combo(Math.min(3, right + 1)); }, [visible, right, Boolean(step)]);

  // The last four seconds are heard. A question left unanswered shows as missed.
  const live = !marked && m.play.phase === 'playing' ? m.play.step : null;
  const before = useRef<number | null>(null);
  useEffect(() => {
    const id = live ? live.index : null;
    const old = before.current;
    if (old !== null && id !== null && old !== id) setLog((l) => (old in l ? l : { ...l, [old]: false }));
    if (id !== null) before.current = id;
    if (!live || !m.deadline || !visible) return;
    const timers = [4, 3, 2, 1].map((s) => window.setTimeout(() => { feedSound.hurry(true); feedSound.tick(); }, Math.max(0, m.deadline! - Date.now() - s * 1000)));
    return () => { timers.forEach(window.clearTimeout); feedSound.hurry(false); };
  }, [live?.question.id, m.deadline, visible]);

  const choose = (option: string) => {
    if (!live || m.busy) return;
    const ok = answers ? answerOf(live.question.id) === option : null;
    setMarked({ step: live, option });
    setLog((l) => ({ ...l, [live.index]: ok }));
    if (ok === null) feedSound.tick(); else if (ok) feedSound.right(right + 1); else feedSound.wrong();
    try { navigator.vibrate?.(ok === false ? [30, 40, 30] : 18); } catch { /* not allowed */ }
    void m.answer(option);
    window.setTimeout(() => setMarked(null), ok === null ? 350 : SHOW_MS);
  };
  return { step, live, marked, log, choose, answerOf, known: answers !== null };
}
type Round = ReturnType<typeof useQuizRound>;

/** Where you are in the quiz, and the time left. */
export function RoundBar({ m, r, total }: { m: Model; r: Round; total: number }) {
  const { t } = useLanguage();
  if (!r.step) return null;
  return (
    <>
      <div className={styles.segs} role="img" aria-label={t('share_question_of', { i: r.step.index + 1, n: total })}>
        {Array.from({ length: total }, (_, i) => {
          const done = r.log[i];
          return <i key={i} className={i === r.step!.index && done === undefined ? styles.n : done === undefined ? undefined : done === null ? styles.n : done ? styles.r : styles.w} />;
        })}
      </div>
      <div className={styles.clock} aria-hidden="true">{r.live && m.deadline && <i key={r.live.question.id} style={{ animationDuration: `${m.play.seconds}s` }} />}</div>
    </>
  );
}

export function RoundCard({ m, r, hot }: { m: Model; r: Round; hot: string }) {
  const { t } = useLanguage();
  const { step, marked } = r;
  if (!step) return null;
  const correct = r.answerOf(step.question.id);
  return (
    <div className={styles.card} style={{ ['--hot' as string]: hot }}>
      {marked && r.known && marked.option === correct && <Burst hot={hot} />}
      <div className={`${styles.body} ${styles.solo}`}>
        <div className={styles.words}>
          <h2 className={`${styles.question} ${step.question.body.length > 90 ? styles.long : ''}`}>{step.question.body}</h2>
          <div className={styles.answers} key={step.question.id}>
            {step.question.options.map((o) => {
              const good = marked && r.known && o.id === correct, bad = r.known && marked?.option === o.id && !good, taken = !r.known && marked?.option === o.id;
              return (
                <button key={o.id} type="button" disabled={Boolean(marked) || m.busy} className={good ? styles.right : bad ? styles.wrong : taken ? styles.taken : marked ? styles.dim : undefined} onClick={() => r.choose(o.id)}>
                  <span>{o.body}</span>
                  {good && <CheckIcon size={22} label={t('fd_is_right')} />}
                  {bad && <CloseIcon size={22} label={t('fd_is_wrong')} />}
                </button>
              );
            })}
          </div>
        </div>
      </div>
    </div>
  );
}
