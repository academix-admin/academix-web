'use client';

import { useEffect, type ReactNode } from 'react';
import { useLanguage } from '@/context/LanguageContext';
import FeedScene from '@/components/FeedScene/FeedScene';
import { AddIcon, CheckIcon, CloseIcon } from '@/components/Icons/Icons';
import { TextInput } from '@academix-admin/forms';
import { authFieldClasses, authStyles } from '@/components/AuthShell/AuthShell';
import actions from '@/styles/actions.module.css';
import { SHARE_MAX_QUESTIONS, SHARE_MIN_OPTIONS } from '@/lib/share/share-rules';
import { isBlank, type useShareMakerModel } from './useShareMakerModel';
import { CAPS } from '@/lib/word-caps';
import styles from './question-card.module.css';

const BOX = 'share-box';
const focusBox = () => requestAnimationFrame(() => document.getElementById(BOX)?.focus());

/**
 * Writing questions on the card people will meet (page standard, "Input"; owner, 26 Dec 2026): the numbers pick a question, the card
 * fills in as you type, the right answer is a tap on it, and ONE box takes everything.
 */
export default function QuestionCard({ m, scene, min, ideas = [], notes = false, foot }: {
  m: ReturnType<typeof useShareMakerModel>; scene: string; min: number; ideas?: string[];
  /** The feed shows why an answer is right. */
  notes?: boolean;
  /** Under an empty card: another way to go. */
  foot?: ReactNode;
}) {
  const { t } = useLanguage();
  const b = m.building, blank = isBlank(b);
  const added = m.draft.questions.length, total = added + (b.at !== null ? 1 : 0), here = b.at ?? total;
  const places = Math.min(SHARE_MAX_QUESTIONS, Math.max(total + 1, min));
  const building = m.mode === 'build', full = building && m.step === 'full';
  const say = b.options.length < SHARE_MIN_OPTIONS ? 'share_add_two' : 'share_tap_right';
  const go = (i: number) => { m.openQuestion(i < total ? i : null); focusBox(); };

  // Coming back to questions already written opens the first, not an empty card.
  useEffect(() => { if (blank && total >= min) m.openQuestion(0); }, []); // eslint-disable-line react-hooks/exhaustive-deps

  const most = m.mode === 'note' ? CAPS.why : m.mode === 'question' || m.step === 'question' ? CAPS.question : CAPS.answer;
  return (
    <div className={styles.root}>
      <div className={styles.places} role="group" aria-label={t('mk_questions')}>
        {Array.from({ length: places }, (_, i) => (
          <button key={i} type="button" className={i < total ? styles.filled : undefined} aria-current={i === here ? 'true' : undefined}
            disabled={i > total} aria-label={i < total ? t('mk_question_n', { n: i + 1 }) : t('mk_question_new')} onClick={() => go(i)}>
            {i === total && total >= min ? <AddIcon size={20} aria-hidden="true" /> : i + 1}
          </button>
        ))}
      </div>

      <div className={styles.card} aria-live="polite">
        <FeedScene scene={scene} live still />
        {b.body
          ? <button type="button" className={styles.body} aria-label={t('mk_rewrite', { q: b.body })} onClick={() => { m.rewriteQuestion(); focusBox(); }}>{b.body}</button>
          : <button type="button" className={`${styles.body} ${styles.ghost}`} onClick={focusBox}>{t('fd_look_hint')}</button>}
        <ul className={styles.choices}>
          {b.options.map((o, i) => (
            <li key={`${i}-${o}`} className={b.right === i ? styles.right : undefined}>
              <button type="button" className={styles.pick} aria-pressed={b.right === i} onClick={() => m.markRight(i)}>
                <i aria-hidden="true">{b.right === i && <CheckIcon size={16} />}</i>{o}
              </button>
              <button type="button" className={styles.drop} aria-label={t('mk_remove_choice', { c: o })} onClick={() => { m.removeChoice(i); focusBox(); }}><CloseIcon size={18} aria-hidden="true" /></button>
            </li>
          ))}
          {Array.from({ length: Math.max(0, SHARE_MIN_OPTIONS - b.options.length) }, (_, i) => <li key={`empty-${i}`} className={styles.empty} aria-hidden="true">{t('share_box_choice', { n: b.options.length + i + 1 })}</li>)}
        </ul>
        {notes && b.note && <p className={styles.note}>{b.note}</p>}
      </div>
      <div className={styles.write}>
      {b.body && b.right === null && <p className={styles.say}>{t(say)}</p>}

      {!full && (m.canAdd || !building) && (
        <TextInput
          id={BOX} name={BOX}
          label={m.mode === 'question' ? t('share_box_question') : m.mode === 'note' ? t('fd_note_label') : m.step === 'question' ? t('share_box_question') : t('share_box_choice', { n: b.options.length + 1 })}
          hint={m.mode === 'note' ? t('fd_note_hint') : m.mode === 'question' || m.step === 'question' ? t(notes ? 'fd_box_hint' : 'share_box_question_hint') : t('share_box_choice_hint')}
          value={m.text} onChange={(v) => m.setText(v)}
          maxLength={most}
          helperText={m.text.length > most - 15 ? t('cap_room', { n: String(most - m.text.length) }) : undefined}
          onKeyDown={(e) => { if (e.key === 'Enter') { e.preventDefault(); m.submitBox(); } }}
          inputProps={{ enterKeyHint: building ? 'next' : 'done' }}
          suffix={<button type="button" className={authStyles.fieldAction} disabled={!m.text.trim()} onClick={() => { m.submitBox(); focusBox(); }}>{t(building ? 'share_add' : 'steps_done')}</button>}
          classNames={authFieldClasses('default')}
        />
      )}
      {m.error && <p className={styles.error} role="alert">{t(m.error)}</p>}

      {!building ? (
        <button type="button" className={actions.link} onClick={m.cancelBox}>{t('cancel_text')}</button>
      ) : blank ? m.canAdd && (
        <>
        {ideas.length > 0 && <div className={styles.ideas}>
          <p>{t('share_ideas')}</p>
          {ideas.map((idea) => <button key={idea} type="button" onClick={() => { m.startFromIdea(idea); focusBox(); }}>{idea}</button>)}
        </div>}
        {foot}
        </>
      ) : (
        <div className={styles.tools}>
          {notes && m.buildingReady && <button type="button" className={actions.link} onClick={() => { m.startNote(); focusBox(); }}>{t(b.note ? 'fd_note_edit' : 'fd_note_add')}</button>}
          <button type="button" className={actions.link} onClick={() => { m.dropBuilding(); focusBox(); }}>{t(b.at !== null ? 'mk_delete_question' : 'mk_clear')}</button>
        </div>
      )}
      </div>
    </div>
  );
}
