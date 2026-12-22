'use client';

import styles from './[poolsId]/page.module.css';

/**
 * The answer part of a question, for every type (one choice, true or false, several, a value on a
 * slider, a word to fill in). Shared by a live quiz and practice (5.4g), so both answer the same way.
 *
 * `reveal` (practice, after answering): the right options are marked, a wrong pick is marked, and for
 * a slider or a fill-in the right answer is written out. Nothing can be changed then.
 *
 * A reverse question (5.4f measure 8) is answered as one choice: the one to pick is the wrong statement,
 * and the area says so above the options.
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
  t: (key: string, vars?: Record<string, string>) => string;
};

export default function AnswerArea({ type, options, disabled, picked, onPick, text, onText, slider, onSlider, onSend, reveal, t }: Props) {
  const locked = disabled || !!reveal;
  if (type === QUESTION_TYPE.slider) {
    return (
      <div className={styles.sliderBox}>
        <span className={styles.sliderValue}>{slider}{options[0]?.options_unit ? ` ${options[0].options_unit}` : ''}</span>
        <input type="range" className={styles.slider} min={options[0]?.options_min ?? 0} max={options[0]?.options_max ?? 100}
          value={slider} onChange={(e) => onSlider(Number(e.target.value))} disabled={locked} aria-label={t('qp_pick_value')} />
        {reveal ? (
          reveal.correctText != null && <p className={styles.revealText}>{t('pr_answer_was', { answer: String(reveal.correctText) })}</p>
        ) : (
          <button type="button" className={styles.primary} disabled={locked || !options[0]}
            onClick={() => onSend([{ options_id: options[0].options_id, options_identity: String(slider) }])}>{t('qp_submit')}</button>
        )}
      </div>
    );
  }
  if (type === QUESTION_TYPE.gap) {
    return (
      <form className={styles.gapBox} onSubmit={(e) => { e.preventDefault(); if (!reveal && options[0] && text.trim()) onSend([{ options_id: options[0].options_id, options_identity: text.trim() }]); }}>
        <input className={styles.gapInput} value={text} onChange={(e) => onText(e.target.value)} disabled={locked}
          placeholder={t('qp_type_answer')} autoFocus autoComplete="off" autoCorrect="off" spellCheck={false} />
        {reveal ? (
          reveal.correctText != null && <p className={styles.revealText}>{t('pr_answer_was', { answer: String(reveal.correctText) })}</p>
        ) : (
          <button type="submit" className={styles.primary} disabled={locked || !text.trim()}>{t('qp_submit')}</button>
        )}
      </form>
    );
  }
  const many = type === QUESTION_TYPE.many;
  return (
    <>
      {type === QUESTION_TYPE.reverse && <p className={styles.reverse}>{t('qp_pick_wrong')}</p>}
      <div className={styles.options} role={many ? 'group' : 'radiogroup'}>
        {options.map((o, i) => {
          const on = picked.includes(o.options_id);
          const right = !!reveal && reveal.correct.includes(o.options_id);
          const wrong = !!reveal && on && !right;
          const cls = [styles.option, on && !reveal ? styles.optionOn : '', right ? styles.optionRight : '', wrong ? styles.optionWrong : ''].filter(Boolean).join(' ');
          return (
            <button key={o.options_id} type="button" disabled={locked} className={cls}
              role={many ? 'checkbox' : 'radio'} aria-checked={on}
              aria-describedby={right ? 'answer-right' : wrong ? 'answer-wrong' : undefined}
              onClick={() => {
                if (many) onPick(on ? picked.filter((x) => x !== o.options_id) : [...picked, o.options_id]);
                else { onPick([o.options_id]); onSend([{ options_id: o.options_id, options_identity: o.options_identity }]); }
              }}>
              <span className={styles.optionKey}>{right ? '✓' : wrong ? '✕' : String.fromCharCode(65 + i)}</span>
              <span className={styles.optionText}>
                {o.options_image && (
                  // eslint-disable-next-line @next/next/no-img-element
                  <img className={styles.optionImage} src={o.options_image} alt="" />
                )}
                {o.options_identity}
              </span>
            </button>
          );
        })}
        {many && !reveal && (
          <button type="button" className={styles.primary} disabled={locked || picked.length === 0}
            onClick={() => onSend(options.filter((o) => picked.includes(o.options_id)).map((o) => ({ options_id: o.options_id, options_identity: o.options_identity })))}>
            {t('qp_submit')}
          </button>
        )}
      </div>
      {reveal && <span id="answer-right" hidden>{t('pr_right_answer')}</span>}
      {reveal && <span id="answer-wrong" hidden>{t('pr_your_answer')}</span>}
      {many && !reveal && <p className={styles.hint}>{t('qp_pick_all')}</p>}
    </>
  );
}
