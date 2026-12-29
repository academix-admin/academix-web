'use client';

import { useEffect, useRef, type ReactNode } from 'react';
import { useLanguage } from '@/context/LanguageContext';
import FeedScene, { hotOf } from '@/components/FeedScene/FeedScene';
import { CheckIcon, ClockIcon, CloseIcon, SoundOffIcon, SoundOnIcon, WarningIcon } from '@/components/Icons/Icons';
import { feedSound } from '@/lib/feed/feed-sound';
import { topicScene } from '@/lib/feed/topic-scene';
import { questionLook, topicBeat } from '@/lib/pictures/looks';
import { useSoundOn } from '@/app/(secondary)/main/quiz-stack/quiz-feed/use-feed-stage';
import Burst from '@/app/(secondary)/main/quiz-stack/quiz-feed/burst';
import { Between } from './Moment';
import { useFit } from '@/hooks/useFit';
import styles from './PlayStage.module.css';

/** By question: right, wrong, or taken but not told. Missing: not reached. */
export type StageLog = Record<number, boolean | null>;
export type StageMark = 'right' | 'wrong' | 'saved' | 'timeUp' | 'notSent';

/** How many right answers in a row, up to the last one given. */
export function runOf(log: StageLog): number {
  let n = 0;
  for (let i = Math.max(-1, ...Object.keys(log).map(Number)); i >= 0 && log[i]; i--) n++;
  return n;
}

/**
 * Where questions are answered (owner, 26 Dec 2026: "the plain background... anywhere it happens" should be like the feed): a live
 * game, practice, and practice with no account. The topic picks the picture and its beat; every right answer in a row brings in more
 * of the beat, and the last four seconds hurry.
 */
export default function PlayStage({ topic, question, between, title, badge, playing, total = 0, at = -1, log = {}, clock, endsAt, onLeave, leaveLabel, children }: {
  /** The topic's name; null while it isn't known (the picture waits). */
  topic: string | null;
  /** The open question: each has another picture, the same one for everybody playing, and never one that shows an answer. */
  question?: { id: string; answers: string[] | null } | null;
  /** Which question is coming, while the card between two questions is up; the picture stays as it was. */
  between?: { n: number; total: number } | null;
  title: string;
  badge?: string;
  /** The beat runs while questions are being answered. */
  playing: boolean;
  total?: number;
  at?: number;
  log?: StageLog;
  /** Time left on this question, or null. */
  clock?: { left: number; total: number } | null;
  /** When the open question closes, for the last seconds' ticks. */
  endsAt?: number | null;
  onLeave: () => void;
  leaveLabel: string;
  children: ReactNode;
}) {
  const { t } = useLanguage();
  const sound = useSoundOn();
  const held = useRef<string | null>(null);
  const scene = between && held.current ? held.current : topic === null ? null : question ? questionLook(topic, question.id, question.answers) : topicScene(topic);
  const beat = topic === null ? null : topicBeat(topic);
  const run = runOf(log);
  useEffect(() => { held.current = scene; }, [scene]);

  useEffect(() => {
    if (!playing || !beat) return;
    feedSound.init(); feedSound.play(beat);
    const start = () => feedSound.init();
    const hide = () => feedSound.sleep(document.hidden);
    window.addEventListener('pointerdown', start, { capture: true });
    document.addEventListener('visibilitychange', hide);
    return () => {
      feedSound.stop();
      window.removeEventListener('pointerdown', start, { capture: true });
      document.removeEventListener('visibilitychange', hide);
    };
  }, [playing, beat]);
  useEffect(() => { feedSound.combo(Math.min(3, run + 1)); }, [run]);
  useEffect(() => {
    if (!endsAt) return;
    const timers = [4, 3, 2, 1].filter((s) => endsAt - Date.now() > s * 1000)
      .map((s) => window.setTimeout(() => { feedSound.hurry(true); feedSound.tick(); }, endsAt - Date.now() - s * 1000));
    return () => { timers.forEach(window.clearTimeout); feedSound.hurry(false); };
  }, [endsAt]);

  const left = clock ? Math.min(clock.left, clock.total) : 0;   // a tick behind, it would open on one second too many
  const low = Boolean(clock && left < 4500);
  return (
    <main className={styles.stage} style={scene ? { ['--hot' as string]: hotOf(scene) } : undefined}>
      {scene && <div className={styles.pic}><FeedScene scene={scene} live /></div>}
      <header className={styles.top}>
        <div className={styles.head}>
          <b>{title}</b>
          {badge && <span className={styles.badge}>{badge}</span>}
          <button type="button" className={styles.round} aria-label={t(sound ? 'fd_sound_off' : 'fd_sound_on')} onClick={() => { feedSound.init(); feedSound.toggle(); }}>
            {sound ? <SoundOnIcon size={24} /> : <SoundOffIcon size={24} />}
          </button>
          <button type="button" className={styles.round} aria-label={leaveLabel} onClick={onLeave}><CloseIcon size={26} /></button>
        </div>
        {total > 0 && at >= 0 && (
          <>
            <div className={styles.segs} role="img" aria-label={t('qp_position', { n: String(at + 1), total: String(total) })}>
              {Array.from({ length: total }, (_, i) => <i key={i} className={i in log ? (log[i] === null ? styles.n : log[i] ? styles.r : styles.w) : i <= at ? styles.n : undefined} />)}
            </div>
            <div className={`${styles.clock} ${low ? styles.low : ''}`} aria-hidden="true">
              <span><i style={{ transform: `scaleX(${clock ? left / clock.total : 0})` }} /></span>
              <b>{clock ? `${Math.ceil(left / 1000)}s` : ''}</b>
            </div>
          </>
        )}
        {playing && run > 1 && (
          <div className={styles.run} key={run} role="status">
            <span aria-hidden="true">{[1, 2, 3].map((n) => <i key={n} className={run >= n ? styles.lit : undefined} />)}</span>
            {t('fd_combo', { n: String(run) })}
          </div>
        )}
      </header>
      <div className={styles.body}>{between ? <Between {...between} /> : children}</div>
    </main>
  );
}

/** The question and what goes under it. */
export function StageQuestion({ id, text, image, children }: { id: string; text: string; image?: string | null; children: ReactNode }) {
  const card = useFit<HTMLDivElement>(`${id}|${text}`);
  return (
    <div className={styles.card} key={id} ref={card}>
      {image && (
        // eslint-disable-next-line @next/next/no-img-element
        <img className={styles.shot} src={image} alt="" />
      )}
      <h1 className={`${styles.question} ${text.length > 90 ? styles.long : ''}`}>{text}</h1>
      {children}
    </div>
  );
}

const MARK_ICON = { right: CheckIcon, saved: CheckIcon, wrong: CloseIcon, timeUp: ClockIcon, notSent: WarningIcon };
/** What became of an answer, over the picture. `words` null: the page says it itself, so only a right one's confetti. */
export function StageSaid({ mark, words, topic }: { mark: StageMark; words: string | null; topic: string | null }) {
  const Icon = MARK_ICON[mark];
  return (
    <>
      {mark === 'right' && <Burst hot={hotOf(topicScene(topic))} />}
      {words && (
        <div className={styles.said} role="status">
          <span className={mark === 'right' ? styles.yes : mark === 'wrong' ? styles.no : undefined} aria-hidden="true"><Icon size={56} /></span>
          <strong>{words}</strong>
        </div>
      )}
    </>
  );
}

/** One message on the picture: nothing to play yet, all answered, closed, failed. */
export function StageEnd({ title, children }: { title: string; children?: ReactNode }) {
  return <div className={styles.end}><h1>{title}</h1>{children}</div>;
}
export function StageWait({ words }: { words: string }) {
  return <div className={styles.dots} role="status" aria-label={words}><i /><i /><i /></div>;
}
/** A round's end: the score on the picture, the rest on a panel. */
export function StageResult({ score, words, best, topic, children }: { score?: string; words?: string; best?: boolean; topic: string | null; children: ReactNode }) {
  return (
    <>
      {best && <Burst hot={hotOf(topicScene(topic))} />}
      <div className={styles.hero}>{score && <strong>{score}</strong>}{words && <span>{words}</span>}</div>
      <div className={styles.panel}>{children}</div>
    </>
  );
}
export const stageLook = { go: styles.go, soft: styles.soft, count: styles.count, hint: styles.hint, learn: styles.learn, source: styles.source, report: styles.report };

/** The sound and feel of an answer's mark. */
export function stageMarked(mark: StageMark, run: number) {
  feedSound.init();
  if (mark === 'right') feedSound.right(run); else if (mark === 'saved') feedSound.tick(); else feedSound.wrong();
  try { navigator.vibrate?.(mark === 'right' || mark === 'saved' ? 18 : [30, 40, 30]); } catch { /* not allowed */ }
}
