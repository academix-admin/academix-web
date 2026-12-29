'use client';

import { useEffect, useMemo, useRef, useState } from 'react';
import { useLanguage } from '@/context/LanguageContext';
import { CheckIcon, CloseIcon } from '@/components/Icons/Icons';
import { Between, CARD_MS, TimeUp } from '@/components/PlayStage/Moment';
import { feedSound } from '@/lib/feed/feed-sound';
import type { useSharePlayModel } from '@/app/(public)/play/[code]/useSharePlayModel';
import type { FeedAnswer } from '@/lib/feed/feed-rules';
import type { ShareStep } from '@/lib/share/share-service';
import Burst from '../quiz-feed/burst';
import { useFit } from '@/hooks/useFit';
import styles from '../quiz-feed/quiz-feed.module.css';

/** How long an answer stays marked: long enough to read the right one after a miss. The server leaves room for this and the card. */
const showFor = (ok: boolean | null, late: boolean) => (late ? 1500 : ok === null ? 350 : ok ? 900 : 1300);
type Model = ReturnType<typeof useSharePlayModel>;

/**
 * A whole quiz, question by question, on the feed's card: the answer is marked, then a card says which question comes next, then it
 * opens and its clock starts. `answers`: a feed quiz is marked in the tap. null: a challenge between friends keeps its answers until
 * it closes, so a tap is only taken, and the bar shows how far along you are.
 */
export function useQuizRound({ m, answers, visible }: { m: Model; answers: FeedAnswer[] | null; visible: boolean }) {
  const [marked, setMarked] = useState<{ step: ShareStep; option: string | null } | null>(null);   // the answer just given (null: time ran out), on show
  const [log, setLog] = useState<Record<number, boolean | null>>({});
  useEffect(() => { if (m.past.length) setLog((l) => ({ ...Object.fromEntries(m.past.map((ok, i) => [i, ok])), ...l })); }, [m.past]);
  const answerOf = (id: string) => answers?.find((a) => a.id === id)?.correct;
  const now = m.play.phase === 'playing' ? m.play.step : null;
  const live = !marked && m.deadline !== null ? now : null;
  const between = now && !marked && !live;
  const step = marked?.step ?? now;
  const right = Object.values(log).filter(Boolean).length;
  useEffect(() => { if (visible && step) feedSound.combo(Math.min(3, right + 1)); }, [visible, right, Boolean(step)]);

  // The card has had its moment and the question is here: open it.
  const since = useRef(0);
  useEffect(() => { if (between) since.current = Date.now(); }, [between]);
  useEffect(() => {
    if (!between || !m.ready) return;
    const id = window.setTimeout(m.begin, Math.max(0, since.current + CARD_MS - Date.now()));
    return () => window.clearTimeout(id);
  }, [between, m.ready, m.begin]);

  const mark = (at: ShareStep, option: string | null) => {
    const ok = answers ? option !== null && answerOf(at.question.id) === option : option === null ? false : null;
    setMarked({ step: at, option });
    setLog((l) => ({ ...l, [at.index]: ok }));
    if (ok === null) feedSound.tick(); else if (ok) feedSound.right(right + 1); else feedSound.wrong();
    try { navigator.vibrate?.(ok === false ? [30, 40, 30] : 18); } catch { /* not allowed */ }
    window.setTimeout(() => setMarked(null), showFor(ok, option === null));
  };
  const markRef = useRef(mark); markRef.current = mark;
  // The last four seconds are heard; then it is said that time is up (the model tells the server).
  useEffect(() => {
    if (!live || !m.deadline) return;
    const left = m.deadline - Date.now();
    const timers = visible ? [4, 3, 2, 1].filter((s) => left > s * 1000).map((s) => window.setTimeout(() => { feedSound.hurry(true); feedSound.tick(); }, left - s * 1000)) : [];
    timers.push(window.setTimeout(() => markRef.current(live, null), Math.max(0, left)));
    return () => { timers.forEach(window.clearTimeout); feedSound.hurry(false); };
  }, [live?.question.id, m.deadline, visible]);

  const choose = (option: string) => {
    if (!live || m.busy) return;
    mark(live, option);
    void m.answer(option);
  };
  /** The time bar's length when the question opened: fixed, so a redraw never restarts it. */
  const clockMs = useMemo(() => (m.deadline === null ? 0 : Math.max(0, m.deadline - Date.now())), [m.deadline]);
  /** Which question the card names: the one that just came, or the one after the answer on its way. */
  const card = between ? { n: now.index + (m.ready || m.resuming ? 1 : 2), total: now.total } : null;
  return { step, live, marked, log, choose, answerOf, known: answers !== null, clockMs, card };
}
type Round = ReturnType<typeof useQuizRound>;

/** Where you are in the quiz, and the time left. */
export function RoundBar({ m, r, total }: { m: Model; r: Round; total: number }) {
  const { t } = useLanguage();
  if (!r.step) return null;
  const at = r.card ? Math.min(r.card.n, total) - 1 : r.step.index;
  return (
    <>
      <div className={styles.segs} role="img" aria-label={t('share_question_of', { i: at + 1, n: total })}>
        {Array.from({ length: total }, (_, i) => {
          const done = r.log[i];
          return <i key={i} className={done === undefined ? (i === at ? styles.n : undefined) : done === null ? styles.n : done ? styles.r : styles.w} />;
        })}
      </div>
      <div className={styles.clock} aria-hidden="true">{r.live && m.deadline && <i key={r.live.question.id} style={{ animationDuration: `${r.clockMs}ms` }} />}</div>
    </>
  );
}

export function RoundCard({ m, r, hot }: { m: Model; r: Round; hot: string }) {
  const { t } = useLanguage();
  const { step, marked } = r;
  const words = useFit<HTMLDivElement>(step?.question.id ?? '');
  if (!step) return null;
  if (r.card) return <div className={styles.card} style={{ ['--hot' as string]: hot }}><Between {...r.card} error={m.error && t(m.error)} onRetry={m.resume} /></div>;
  const correct = r.answerOf(step.question.id);
  return (
    <div className={styles.card} style={{ ['--hot' as string]: hot }}>
      {marked && r.known && marked.option === correct && <Burst hot={hot} />}
      {marked && marked.option === null && <TimeUp />}
      <div className={`${styles.body} ${styles.solo}`}>
        <div className={`${styles.words} ${styles.enter}`} key={step.question.id} ref={words}>
          <h2 className={`${styles.question} ${step.question.body.length > 90 ? styles.long : ''}`}>{step.question.body}</h2>
          <div className={`${styles.answers} ${step.question.options.every((o) => o.body.length < 15) ? styles.pair : ''}`}>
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
