'use client';

import { useUserData } from '@/lib/stacks/user-stack';
import { useCallback, useEffect, useState } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useLanguage } from '@/context/LanguageContext';
import { useOpen } from '@/lib/stacks/open-stack';
import { useAuthContext } from '@/providers/AuthProvider';
import { supabaseBrowser } from '@/lib/supabase/client';
import PlayStage, { StageEnd, StageQuestion, StageResult, StageSaid, StageWait, runOf, stageLook, stageMarked, type StageLog } from '@/components/PlayStage/PlayStage';
import { CARD_MS, TimeUp, wait } from '@/components/PlayStage/Moment';
import actions from '@/styles/actions.module.css';
import AnswerArea, { type AnswerData, type AnswerOption } from '../../../(secondary)/quiz/answer-area';
import WhyNote from '../../../(secondary)/quiz/why-note';
import { CheckIcon, CloseIcon, ForwardIcon } from '@/components/Icons/Icons';
import { roundWords } from '@/lib/feed/feed-rules';
import { feedDevice } from '@/lib/feed/feed-service';
import { shareLink } from '../share';
import LookBack from '@/components/PlayStage/LookBack';
import styles from '../practise.module.css';

/**
 * A free practice round for anyone (ACADEMIX_PLAN 5.4g items 6 and 8): up to 10 practice-bank questions
 * on a topic (`practice_public_round`), on the same stage and clock as a live quiz, right or wrong after
 * each. Nothing is sent back or stored: the round carries its answers, and the score is only shown.
 * Then: Sign up to play live, Practise again, Send to a friend.
 */

type Question = {
  question_data: { questions_id: string; questions_image?: string | null; questions_text: string };
  options_data: AnswerOption[];
  question_time_data: { question_time_value: number };
  question_type_data: { question_type_local_identity: string };
  correct_options: string[];
  explanation?: string | null;
  source?: string | null;
};
type Phase =
  | { kind: 'loading' }
  | { kind: 'error' }
  | { kind: 'not_enough' }
  | { kind: 'gone' }
  | { kind: 'answering'; i: number; endsAt: number }
  | { kind: 'between'; n: number; total: number }
  | { kind: 'reveal'; i: number; right: boolean; late: boolean }
  | { kind: 'done' };

/** `names`: the topic's, known before its questions are, so the picture is there at once. The English one is what the feed calls the subject. */
export default function PractiseRound({ topicId, names }: { topicId: string; names: { en: string | null; fr: string | null } }) {
  const { userData } = useUserData();
  const { t, lang } = useLanguage();
  const router = useRouter();
  const { hasValidSession } = useAuthContext();
  const { games } = useOpen();
  // The round is this screen's own play state (like the signed-in practice page), never shared data.
  const [round, setRound] = useState<{ topic: string; questions: Question[] } | null>(null);
  const [phase, setPhase] = useState<Phase>({ kind: 'loading' });
  const [picked, setPicked] = useState<string[]>([]);
  // A slider's value and a typed word: kept here, as a live quiz.
  const [text, setText] = useState('');
  const [slider, setSlider] = useState(0);
  const [log, setLog] = useState<StageLog>({});
  const right = Object.values(log).filter(Boolean).length;
  const [now, setNow] = useState(Date.now());
  const [copied, setCopied] = useState(false);

  const start = useCallback(async () => {
    setPhase({ kind: 'loading' }); setLog({}); setPicked([]); setText('');
    const { data, error } = await supabaseBrowser.rpc('practice_public_round', { p_locale: lang, p_topic_id: topicId, p_count: 10 });
    // A link that was cut or mistyped: there is no such topic, and trying again would never help.
    if (error?.code === '22P02' || (data?.status === 'Practice.not_enough' && !data.topic?.topics_identity)) { setPhase({ kind: 'gone' }); return; }
    if (error || !data) { setPhase({ kind: 'error' }); return; }
    const topic = data.topic?.topics_identity ?? '';
    if (data.status === 'Practice.not_enough') { setRound({ topic, questions: [] }); setPhase({ kind: 'not_enough' }); return; }
    if (data.status !== 'Practice.ready') { setPhase({ kind: 'error' }); return; }
    const questions = (data.questions ?? []) as Question[];
    setRound({ topic, questions });
    setSlider(Number(questions[0].options_data[0]?.options_min ?? 0));
    setPhase({ kind: 'answering', i: 0, endsAt: Date.now() + questions[0].question_time_data.question_time_value * 1000 });
  }, [lang, topicId]);

  useEffect(() => { void start(); }, [start]);

  useEffect(() => {
    if (phase.kind !== 'answering') return;
    const id = window.setInterval(() => setNow(Date.now()), 200);
    return () => window.clearInterval(id);
  }, [phase.kind]);

  const answer = useCallback((data: AnswerData) => {
    if (phase.kind !== 'answering' || !round) return;
    const q = round.questions[phase.i];
    const late = Date.now() > phase.endsAt;
    const ids = data.map((d) => d.options_id);
    const ok = !late && ids.length === q.correct_options.length && q.correct_options.every((c) => ids.includes(c));
    const marks = { ...log, [phase.i]: ok };
    setLog(marks);
    stageMarked(ok ? 'right' : ids.length ? 'wrong' : 'timeUp', runOf(marks));
    setPhase({ kind: 'reveal', i: phase.i, right: ok, late: late || ids.length === 0 });
  }, [phase, round, log]);

  useEffect(() => {
    if (phase.kind === 'answering' && now >= phase.endsAt) answer([]);
  }, [now, phase, answer]);

  const next = async () => {
    if (phase.kind !== 'reveal' || !round) return;
    setPicked([]); setText('');
    const i = phase.i + 1;
    if (i >= round.questions.length) { feedDevice.addTaste(names.en, 3); setPhase({ kind: 'done' }); return; }
    setSlider(Number(round.questions[i].options_data[0]?.options_min ?? 0));
    setPhase({ kind: 'between', n: i + 1, total: round.questions.length });
    await wait(CARD_MS);
    setPhase({ kind: 'answering', i, endsAt: Date.now() + round.questions[i].question_time_data.question_time_value * 1000 });
  };

  const share = async () => {
    // Beat my score (owner, 23 Dec): the score goes with the link once the round is done.
    const text = phase.kind === 'done' ? t('pp_beat_me', { n: String(right), total: String(total), topic: round?.topic ?? '' }) : t('pp_share_text', { topic: round?.topic ?? '' });
    const done = await shareLink(`/practise/${topicId}`, text, userData?.usersUsername, phase.kind === 'done' ? { n: right, total } : null);
    if (done === 'copied') { setCopied(true); window.setTimeout(() => setCopied(false), 2500); }
  };

  const leave = () => (window.history.length > 1 ? router.back() : router.replace('/practise'));
  const total = round?.questions.length ?? 0;
  const topic = round?.topic || (lang === 'fr' ? names.fr ?? names.en : names.en);
  const between = phase.kind === 'between' ? phase : null;
  const open = phase.kind === 'answering' || phase.kind === 'reveal' ? phase : null;
  const q = open ? round?.questions[open.i] : undefined;

  let content: React.ReactNode;
  if (phase.kind === 'loading' || between) content = <StageWait words={t('pr_loading')} />;
  else if (phase.kind === 'error') content = <StageEnd title={t('pr_error')}><button type="button" className={stageLook.go} onClick={() => void start()}>{t('try_again')}</button></StageEnd>;
  else if (phase.kind === 'not_enough') {
    content = (
      <StageEnd title={t('pp_none_title')}>
        <p>{t('pp_none_body', { topic: topic ?? '' })}</p>
        <Link className={actions.primary} href="/practise">{t('pp_other_topics')}</Link>
      </StageEnd>
    );
  } else if (phase.kind === 'gone') {
    content = <StageEnd title={t('pp_gone_title')}><p>{t('pp_gone_body')}</p><Link className={actions.primary} href="/practise">{t('pp_other_topics')}</Link></StageEnd>;
  } else if (open && q) {
    const reveal = open.kind === 'reveal' ? open : null;
    const words = reveal ? t(reveal.right ? 'qp_right' : reveal.late ? 'qp_times_up' : 'pr_not_quite') : '';
    content = (
      <>
        <StageQuestion id={q.question_data.questions_id} text={q.question_data.questions_text} image={q.question_data.questions_image}>
          <AnswerArea type={q.question_type_data.question_type_local_identity} options={q.options_data} disabled={false}
            picked={picked} onPick={setPicked} text={text} onText={setText} slider={slider} onSlider={setSlider} onSend={answer}
            reveal={reveal ? { correct: q.correct_options, correctText: null } : null} t={t} />
          {reveal && (
            <WhyNote right={reveal.right} words={words} explanation={q.explanation} source={q.source} t={t}>
              <button type="button" className={stageLook.go} onClick={() => void next()} autoFocus>{open.i + 1 < total ? t('pr_next') : t('pr_see_score')}</button>
            </WhyNote>
          )}
        </StageQuestion>
        {reveal && <StageSaid mark={reveal.right ? 'right' : 'wrong'} words={null} topic={topic} />}
        {reveal?.late && <TimeUp brief />}
      </>
    );
  } else {
    content = (
      <StageResult topic={topic} score={`${right}/${total}`} words={t(roundWords(right, total))} best={total > 0 && right === total}>
        <div className={styles.result}>
          <p className={styles.state}>{t(games ? 'pp_done_body' : 'pp_done_free')}</p>
          <button type="button" className={`${actions.primary} ${styles.dare}`} onClick={() => void share()}><ForwardIcon size={20} />{copied ? t('pp_copied') : t('pp_beat_button')}</button>
          <button type="button" className={actions.secondary} onClick={() => void start()}>{t('pr_again')}</button>
          <Link className={styles.other} href={hasValidSession ? '/main' : '/signup'}>{t(hasValidSession ? 'pr_play_for_real' : 'pp_sign_up')}</Link>
          <Link className={styles.other} href="/practise">{t('pp_other_topics')}</Link>
          {round && (
            <LookBack items={round.questions.map((x, i) => ({
              id: x.question_data.questions_id, question: x.question_data.questions_text ?? '', right: log[i] === true,
              answer: x.options_data.filter((o) => x.correct_options.includes(o.options_id)).map((o) => o.options_identity).filter(Boolean).join(', '),
            }))} />
          )}
        </div>
      </StageResult>
    );
  }

  return (
    <PlayStage
      topic={phase.kind === 'gone' ? topic ?? '' : topic} question={q && { id: q.question_data.questions_id, answers: q.options_data.map((o) => o.options_identity) }} title={topic || t('pp_title')} badge={t('pr_badge')} between={between} playing={Boolean(open ?? between)} total={total} at={between ? between.n - 1 : open ? open.i : -1} log={log}
      clock={phase.kind === 'answering' && q ? { left: Math.max(0, phase.endsAt - now), total: q.question_time_data.question_time_value * 1000 } : null}
      endsAt={phase.kind === 'answering' ? phase.endsAt : null} onLeave={leave} leaveLabel={t('pr_leave')}
    >
      {content}
    </PlayStage>
  );
}
