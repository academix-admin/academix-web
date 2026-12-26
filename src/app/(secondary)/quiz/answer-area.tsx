'use client';

import { CheckIcon, CloseIcon } from '@/components/Icons/Icons';
import styles from '@/components/PlayStage/PlayStage.module.css';

/**
 * The answer part of a question, for every type (one choice, true or false, several, a value on a slider, a word to fill in), on the
 * play stage. Shared by a live quiz and practice, so both answer the same way.
 *
 * `reveal` (practice): the right options are marked, and a slider's or a fill-in's right answer is written out.
 * `mark` (a live quiz, which never tells the right answer): what they tapped turns right or wrong where it is.
 * A reverse question (5.4f measure 8) is answered as one choice: the one to pick is the wrong statement, and the area says so.
 */

export type AnswerOption = {
  options_id: string;
  options_identity: string;
  options_image?: string | null;
  options_min?: number | null;
  options_max?: number | null;
  options_unit?: string | null;
};
export type AnswerData = { options_id: string; options_identity: string }[];

export const QUESTION_TYPE = {
  one: 'QuestionType.one_choice',
  tf: 'QuestionType.true_false',
  many: 'QuestionType.multiple_choice',
  slider: 'QuestionType.slider',
  gap: 'QuestionType.fill_gap',
  reverse: 'QuestionType.reverse',
};

type Props = {
  type: string;
  options: AnswerOption[];
  disabled: boolean;
  picked: string[];
  onPick: (ids: string[]) => void;
  text: string;
  onText: (s: string) => void;
  slider: number;
  onSlider: (n: number) => void;
  onSend: (data: AnswerData) => void;
  reveal?: { correct: string[]; correctText?: string | null } | null;
  mark?: 'right' | 'wrong' | null;
  t: (key: string, vars?: Record<string, string>) => string;
};

export default function AnswerArea({ type, options, disabled, picked, onPick, text, onText, slider, onSlider, onSend, reveal, mark, t }: Props) {
  const locked = disabled || !!reveal || !!mark;
  const was = reveal && reveal.correctText != null && <p className={styles.was}>{t('pr_answer_was', { answer: String(reveal.correctText) })}</p>;
  if (type === QUESTION_TYPE.slider) {
    const o = options[0], min = Number(o?.options_min ?? 0), max = Number(o?.options_max ?? 100), unit = o?.options_unit ?? '';
    return (
      <>
        <output className={styles.value}>{slider}{unit && <small> {unit}</small>}</output>
        <input type="range" className={styles.slide} style={{ ['--p' as string]: `${max > min ? ((slider - min) / (max - min)) * 100 : 0}%` }} min={min} max={max}
          value={slider} onChange={(e) => onSlider(Number(e.target.value))} disabled={locked} aria-label={t('qp_pick_value')} />
        <div className={styles.ends} aria-hidden="true"><span>{min}</span><span>{max}</span></div>
        {reveal ? was : <button type="button" className={styles.go} disabled={locked || !o} onClick={() => onSend([{ options_id: o.options_id, options_identity: String(slider) }])}>{t('qp_submit')}</button>}
      </>
    );
  }
  if (type === QUESTION_TYPE.gap) {
    return (
      <form className={styles.answers} onSubmit={(e) => { e.preventDefault(); if (!locked && options[0] && text.trim()) onSend([{ options_id: options[0].options_id, options_identity: text.trim() }]); }}>
        <input className={styles.typed} value={text} onChange={(e) => onText(e.target.value)} disabled={locked} aria-label={t('qp_type_answer')}
          placeholder={t('qp_type_answer')} autoFocus autoComplete="off" autoCorrect="off" spellCheck={false} />
        {reveal ? was : <button type="submit" className={styles.go} disabled={locked || !text.trim()}>{t('qp_submit')}</button>}
      </form>
    );
  }
  const many = type === QUESTION_TYPE.many;
  const tiles = options.some((o) => o.options_image);
  const shape = tiles ? styles.tiles : type === QUESTION_TYPE.tf ? styles.two : '';
  return (
    <>
      {type === QUESTION_TYPE.reverse && <p className={styles.ask}>{t('qp_pick_wrong')}</p>}
      {many && !reveal && <p className={styles.ask}>{t('qp_pick_all')}</p>}
      <div className={`${styles.answers} ${shape}`} role={many ? 'group' : 'radiogroup'}>
        {options.map((o) => {
          const on = picked.includes(o.options_id);
          const right = reveal ? reveal.correct.includes(o.options_id) : on && mark === 'right';
          const wrong = on && !right && (Boolean(reveal) || mark === 'wrong');
          const cls = right ? styles.right : wrong ? styles.wrong : on ? styles.on : reveal || mark || (disabled && !picked.length) ? styles.dim : undefined;
          return (
            <button key={o.options_id} type="button" disabled={locked} className={cls} role={many ? 'checkbox' : 'radio'} aria-checked={on}
              onClick={() => {
                if (many) onPick(on ? picked.filter((x) => x !== o.options_id) : [...picked, o.options_id]);
                else { onPick([o.options_id]); onSend([{ options_id: o.options_id, options_identity: o.options_identity }]); }
              }}>
              {o.options_image && (
                // eslint-disable-next-line @next/next/no-img-element
                <img src={o.options_image} alt="" />
              )}
              <span>{o.options_identity}</span>
              {right ? <CheckIcon size={24} label={t('fd_is_right')} /> : wrong ? <CloseIcon size={24} label={t('fd_is_wrong')} />
                : many && !reveal && !mark && <i className={styles.box} aria-hidden="true">{on && <CheckIcon size={18} />}</i>}
            </button>
          );
        })}
      </div>
      {many && !reveal && !mark && (
        <button type="button" className={styles.go} disabled={locked || picked.length === 0}
          onClick={() => onSend(options.filter((o) => picked.includes(o.options_id)).map((o) => ({ options_id: o.options_id, options_identity: o.options_identity })))}>
          {t('qp_submit')}
        </button>
      )}
    </>
  );
}

/** The reading time of a live question: the answers' places are kept, so nothing jumps when they come. */
export function AnswerPlaces({ type }: { type: string }) {
  const n = type === QUESTION_TYPE.tf ? 2 : type === QUESTION_TYPE.slider || type === QUESTION_TYPE.gap ? 1 : 4;
  return <div className={`${styles.answers} ${n === 2 ? styles.two : ''}`} aria-hidden="true">{Array.from({ length: n }, (_, i) => <i key={i} className={styles.ghost} style={{ animationDelay: `${i * 0.12}s` }} />)}</div>;
}
