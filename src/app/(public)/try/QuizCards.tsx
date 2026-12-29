'use client';

import { useEffect, type ReactNode } from 'react';
import { TextInput } from '@academix-admin/forms';
import { useLanguage } from '@/context/LanguageContext';
import { authFieldClasses } from '@/components/AuthShell/AuthShell';
import Steps, { type Step } from '@/components/Steps/Steps';
import { ChevronLeftIcon } from '@/components/Icons/Icons';
import { SHARE_MIN_QUESTIONS, buildingProblem } from '@/lib/share/share-rules';
import { topicScene } from '@/lib/feed/topic-scene';
import QuestionCard from '@/app/(secondary)/main/home-stack/share-maker/question-card';
import { isBlank, useShareMakerModel } from '@/app/(secondary)/main/home-stack/share-maker/useShareMakerModel';
import styles from './group/try.module.css';

const IDEAS = ['share_prompt_1', 'share_prompt_2', 'share_prompt_3', 'share_prompt_4', 'share_prompt_5', 'share_prompt_6', 'share_prompt_7', 'share_prompt_8', 'share_prompt_9', 'share_prompt_10'];

/**
 * Writing a quiz with no account (/try/quiz, /try/group): the app's own maker, one question a screen on the card people will meet and one
 * box for everything (it was a long form of small fields). What is written stays on this phone until it is sent.
 */
export default function QuizCards({ title, groupId = null, about = false, intro, ready, onMade, onLeave }: {
  title: string; groupId?: string | null;
  /** A quiz about yourself: it starts with your name, and offers questions people ask. */
  about?: boolean;
  /** Above the first screen only. */
  intro?: ReactNode;
  /** Before it is sent: a temporary account when there is none. What went wrong, or null. */
  ready: () => Promise<string | null>;
  onMade: (made: { code: string; title: string }) => void;
  onLeave?: () => void;
}) {
  const { t, lang } = useLanguage();
  const m = useShareMakerModel(() => title, groupId, false, lang), b = m.building, blank = isBlank(b);
  const count = m.draft.questions.length + (blank ? 0 : 1), used = new Set([...m.draft.questions.map((q) => q.body.trim()), b.body.trim()]);
  const name = m.draft.title.trim(), scene = topicScene(m.draft.title);
  useEffect(() => { if (m.made) { onMade(m.made); m.startAnother(); } }, [m.made]); // eslint-disable-line react-hooks/exhaustive-deps

  const steps: Step[] = [
    {
      id: 'questions', name: t('mk_questions'), title: t(about ? 'mk_s_about_you' : 'mk_s_questions'), note: t(about ? 'mk_s_about_you_note' : 'try_questions_note'),
      ready: blank ? m.draft.questions.length >= SHARE_MIN_QUESTIONS : m.buildingReady, problem: t(blank ? 'share_problem_count' : buildingProblem(b) ?? 'share_problem_count'), summary: String(count),
      nextLabel: !blank && count < SHARE_MIN_QUESTIONS ? t('mk_next_question', { n: count + 1, min: SHARE_MIN_QUESTIONS }) : undefined,
      onNext: () => {
        if (m.text.trim()) { m.submitBox(); return true; }     // words still in the box go on the card first
        if (blank || !m.buildingReady) return false;
        m.openQuestion(null);
        return count < SHARE_MIN_QUESTIONS;
      },
      body: <QuestionCard m={m} scene={scene} min={SHARE_MIN_QUESTIONS} ideas={about ? IDEAS.map((k) => t(k)).filter((x) => !used.has(x)).slice(0, 4) : []} />,
    },
    {
      id: 'name', name: t('tg_quiz_title'), title: t('try_name'), note: about ? t('try_name_note') : undefined, ready: name.length >= 3 && name.length <= 80, problem: t('share_problem_title'), summary: name,
      body: <TextInput id="quiz-name" name="quiz-name" label={t('tg_quiz_title')} hint={title} value={m.draft.title} onChange={m.setTitle} maxLength={80} classNames={authFieldClasses('default')} />,
    },
  ];
  const at = Math.min(m.at, steps.length), leave = at > 0 ? () => m.setAt(at - 1) : onLeave;
  const send = async () => {
    const wrong = await ready();
    if (wrong) { m.fail(wrong); return; }
    await m.publish();
  };
  return (
    <div className={styles.maker}>
      {at === 0 && intro}
      {leave && <button type="button" className={styles.goBack} onClick={leave}><ChevronLeftIcon size={22} />{t('back')}</button>}
      <Steps steps={steps} at={at} onAt={m.setAt} lastTitle={t('try_last')} lastNote={t('try_last_note')} error={m.error && t(m.error)} finish={{ label: t('tg_publish'), run: () => void send() }} finishing={m.busy} />
    </div>
  );
}
