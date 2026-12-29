'use client';

import { useEffect, useRef, useState, type ReactNode } from 'react';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { useLanguage } from '@/context/LanguageContext';
import { ChevronRightIcon } from '@/components/Icons/Icons';
import styles from './Steps.module.css';

export type Step = {
  id: string;
  /** What this step is called in the last look: "Picture". */
  name: string;
  /** The question it asks, and one short line under it. */
  title: string; note?: string;
  /** Enough is here to go on. `problem` says what is missing when they try anyway. */
  ready: boolean; problem?: string;
  /** The field says `problem` itself, so it is not said again under it. */
  said?: boolean;
  /** What they chose, in a few words, for the last look. */
  summary: ReactNode;
  body: ReactNode;
  /** It already has a good answer: Continue passes it by, and the last look opens it. */
  optional?: boolean;
  /** The step has more to do on this screen (the next question). Its own word for the button, and `true` when it used the tap. */
  nextLabel?: string; onNext?: () => boolean;
};

/**
 * The one way a page asks for more than two things (page standard, "Input"; owner, 26 Dec 2026: the forms "look too much").
 * One question a screen, what it is becoming beside it, then one last look where every answer opens again with a tap.
 * The page keeps `at` and the answers (state-stack), so leaving and coming back loses nothing. `steps.length` is the last look.
 */
export default function Steps({ steps, at, onAt, preview, lastTitle, lastNote, finish, finishing = false, blocked = false, error, children }: {
  steps: Step[]; at: number; onAt: (at: number) => void;
  /** What they are making, filling in as they go: beside the form on a wide page, in the last look on a phone. */
  preview?: ReactNode;
  lastTitle: string; lastNote?: string;
  finish: { label: string; run: () => void };
  finishing?: boolean;
  /** Something is still being saved (a picture): the button waits. */
  blocked?: boolean;
  /** Why finishing didn't work: said at the top, in view, never behind the button. */
  error?: string | null;
  /** Under the rows of the last look: a price, another way on. */
  children?: ReactNode;
}) {
  const { t } = useLanguage();
  const last = at >= steps.length;
  const step = last ? null : steps[at];
  const heading = useRef<HTMLHeadingElement>(null);
  const [tried, setTried] = useState(0);                 // each press of Continue with something missing
  const missingLine = useRef<HTMLParagraphElement>(null);
  // Said where it can be read: a long step would leave it under the button.
  useEffect(() => { if (tried) missingLine.current?.scrollIntoView({ block: 'nearest', behavior: 'smooth' }); }, [tried]);
  const [changing, setChanging] = useState(false);     // opened from the last look: one button takes them back to it
  const first = useRef(true);
  useEffect(() => {
    setTried(0);
    if (first.current) { first.current = false; return; }
    heading.current?.focus({ preventScroll: true });
    heading.current?.scrollIntoView({ block: 'end' });
  }, [at]);

  // The bar counts the screens on the way: an optional one is opened from the last look, so it stands there.
  const path = steps.filter((s) => !s.optional);
  const along = step && !step.optional ? path.indexOf(step) : path.length;
  useEffect(() => { if (error) heading.current?.scrollIntoView({ block: 'end' }); }, [error, finishing]);
  const missing = steps.findIndex((s) => !s.ready);
  const go = () => {
    if (finishing || blocked) return;
    if (!step) {
      if (missing >= 0) { setChanging(true); onAt(missing); return; }
      finish.run(); return;
    }
    if (step.onNext?.()) { setTried(0); return; }
    if (!step.ready) { setTried(tried + 1); return; }
    const next = steps.findIndex((s, i) => i > at && !s.optional);
    if (changing || step.optional || next < 0) { setChanging(false); onAt(steps.length); } else onAt(next);
  };

  return (
    <div className={styles.root}>
      <div className={styles.main}>
        <div className={styles.bar} role="progressbar" aria-valuemin={1} aria-valuemax={path.length + 1} aria-valuenow={along + 1} aria-label={t('steps_progress')}>
          {[...path, null].map((s, i) => <i key={s?.id ?? 'last'} className={i < along ? styles.done : i === along ? styles.now : undefined} />)}
        </div>
        <form key={step?.id ?? 'last'} className={styles.step} onSubmit={(e) => { e.preventDefault(); go(); }}>
          <header className={styles.head}>
            <h2 ref={heading} tabIndex={-1}>{step ? step.title : lastTitle}</h2>
            {(step ? step.note : lastNote) && <p>{step ? step.note : lastNote}</p>}
            {!step && error && <p className={styles.problem} role="alert">{error}</p>}
          </header>
          {step ? step.body : (
            <>
              {preview && <div className={styles.look}>{preview}</div>}
              <ul className={styles.rows}>
                {steps.map((s, i) => (
                  <li key={s.id}>
                    <button type="button" onClick={() => { setChanging(true); onAt(i); }}>
                      <span className={styles.rowName}>{s.name}</span>
                      <span className={s.ready ? styles.rowValue : styles.rowMissing}>{s.ready ? s.summary : s.problem ?? t('steps_missing')}</span>
                      <ChevronRightIcon size={20} aria-hidden="true" />
                    </button>
                  </li>
                ))}
              </ul>
              {children}
            </>
          )}
          {step && tried > 0 && !step.ready && !step.said && <p ref={missingLine} className={styles.problem} role="alert">{step.problem ?? t('steps_missing')}</p>}
          <button type="submit" hidden aria-hidden="true" tabIndex={-1} />
        </form>
        <FloatingActionSpacer />
      </div>
      {preview && <aside className={styles.aside} aria-label={t('ads_preview')}>{preview}</aside>}
      <FloatingAction label={step ? step.nextLabel ?? (changing || step.optional ? t('steps_done') : t('steps_next')) : finish.label} onClick={go} align="center" wide loading={finishing || blocked} />
    </div>
  );
}

/** Big picture choices for a step that asks "which one?". */
export function ChoiceTiles<T extends string>({ options, value, onPick, label }: { options: { value: T; label: string; picture: ReactNode; note?: string }[]; value: T | null; onPick: (v: T) => void; label: string }) {
  return (
    <div className={styles.tiles} role="radiogroup" aria-label={label}>
      {options.map((o) => (
        <button key={o.value} type="button" role="radio" aria-checked={value === o.value} className={styles.tile} onClick={() => onPick(o.value)}>
          <span className={styles.tilePicture}>{o.picture}</span>
          <span className={styles.tileWords}><b>{o.label}</b>{o.note && <span>{o.note}</span>}</span>
        </button>
      ))}
    </div>
  );
}
