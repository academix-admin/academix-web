'use client';

import { useUserData } from '@/lib/stacks/user-stack';
import { useCallback, useEffect, useState } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useAuthContext } from '@/providers/AuthProvider';
import { supabaseBrowser } from '@/lib/supabase/client';
import LoadingView from '@/components/LoadingView/LoadingView';
import ErrorView from '@/components/ErrorView/ErrorView';
import AnswerArea, { type AnswerData, type AnswerOption } from '../../../(secondary)/quiz/answer-area';
import quiz from '../../../(secondary)/quiz/[poolsId]/page.module.css';
import WhyNote from '../../../(secondary)/quiz/why-note';
import { shareLink } from '../share';
import styles from '../practise.module.css';

/**
 * A free practice round for anyone (ACADEMIX_PLAN 5.4g items 6 and 8): up to 10 practice-bank questions
 * on a topic (`practice_public_round`), on the same screen and clock as a live quiz, right or wrong after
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
  | { kind: 'answering'; i: number; endsAt: number }
  | { kind: 'reveal'; i: number; right: boolean; late: boolean }
  | { kind: 'done' };

export default function PractiseRound({ topicId }: { topicId: string }) {
  const { theme } = useTheme();
  const { userData } = useUserData();
  const { t, lang } = useLanguage();
  const router = useRouter();
  const { hasValidSession } = useAuthContext();
  // The round is this screen's own play state (like the signed-in practice page), never shared data.
  const [round, setRound] = useState<{ topic: string; questions: Question[] } | null>(null);
  const [phase, setPhase] = useState<Phase>({ kind: 'loading' });
  const [picked, setPicked] = useState<string[]>([]);
  const [right, setRight] = useState(0);
  const [now, setNow] = useState(Date.now());
  const [copied, setCopied] = useState(false);

  const start = useCallback(async () => {
    setPhase({ kind: 'loading' }); setRight(0); setPicked([]);
    const { data, error } = await supabaseBrowser.rpc('practice_public_round', { p_locale: lang, p_topic_id: topicId, p_count: 10 });
    if (error || !data) { setPhase({ kind: 'error' }); return; }
    const topic = data.topic?.topics_identity ?? '';
    if (data.status === 'Practice.not_enough') { setRound({ topic, questions: [] }); setPhase({ kind: 'not_enough' }); return; }
    if (data.status !== 'Practice.ready') { setPhase({ kind: 'error' }); return; }
    const questions = (data.questions ?? []) as Question[];
    setRound({ topic, questions });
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
    if (ok) setRight((n) => n + 1);
    setPhase({ kind: 'reveal', i: phase.i, right: ok, late: late || ids.length === 0 });
  }, [phase, round]);

  useEffect(() => {
    if (phase.kind === 'answering' && now >= phase.endsAt) answer([]);
  }, [now, phase, answer]);

  const next = () => {
    if (phase.kind !== 'reveal' || !round) return;
    setPicked([]);
    const i = phase.i + 1;
    if (i >= round.questions.length) { setPhase({ kind: 'done' }); return; }
    setPhase({ kind: 'answering', i, endsAt: Date.now() + round.questions[i].question_time_data.question_time_value * 1000 });
  };

  const share = async () => {
    // Beat my score (owner, 23 Dec): the score goes with the link once the round is done.
    const text = phase.kind === 'done' ? t('pp_beat_me', { n: String(right), total: String(total), topic: round?.topic ?? '' }) : t('pp_share_text', { topic: round?.topic ?? '' });
    const done = await shareLink(`/practise/${topicId}`, text, userData?.usersUsername);
    if (done === 'copied') { setCopied(true); window.setTimeout(() => setCopied(false), 2500); }
  };

  const leave = () => (window.history.length > 1 ? router.back() : router.replace('/practise'));
  const inRound = phase.kind === 'answering' || phase.kind === 'reveal';
  const total = round?.questions.length ?? 0;

  const header = (
    <header className={quiz.bar}>
      <button type="button" className={quiz.back} onClick={leave} aria-label={t('pr_leave')}>
        <svg width="20" height="20" viewBox="0 0 24 24" aria-hidden="true"><path d="M15 6l-6 6 6 6" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
      </button>
      <span className={quiz.barTitle}>{inRound ? t('qp_position', { n: String(phase.i + 1), total: String(total) }) : t('pp_title')}</span>
      <span className={styles.badge}>{t('pr_badge')}</span>
    </header>
  );

  let content: React.ReactNode;
  if (phase.kind === 'loading') content = <LoadingView text={t('pr_loading')} />;
  else if (phase.kind === 'error') content = <ErrorView text={t('pr_error')} buttonText={t('try_again')} onButtonClick={() => void start()} />;
  else if (phase.kind === 'not_enough') {
    content = (
      <div className={quiz.end}>
        <h1 className={quiz.endTitle}>{t('pp_none_title')}</h1>
        <p className={quiz.endBody}>{t('pp_none_body', { topic: round?.topic ?? '' })}</p>
        <Link className={styles.primary} href="/practise">{t('pp_other_topics')}</Link>
      </div>
    );
  } else if (inRound && round) {
    const q = round.questions[phase.i];
    const limit = q.question_time_data.question_time_value * 1000;
    const left = phase.kind === 'reveal' ? 0 : Math.max(0, phase.endsAt - now);
    content = (
      <div className={quiz.play}>
        <div className={quiz.steps} aria-hidden="true">
          {round.questions.map((_, i) => <i key={i} className={i < phase.i ? quiz.stepDone : i === phase.i ? quiz.stepNow : undefined} />)}
        </div>
        {phase.kind === 'reveal' ? (
          <div className={phase.right ? `${styles.verdict} ${styles.verdictRight}` : `${styles.verdict} ${styles.verdictWrong}`} role="status">
            <span className={styles.verdictMark} aria-hidden="true">{phase.right ? '✓' : '✕'}</span>
            <span>{phase.right ? t('qp_right') : phase.late ? t('qp_times_up') : t('pr_not_quite')}</span>
          </div>
        ) : (
          <div className={quiz.clock}>
            <span className={quiz.clockBar}><i style={{ width: `${(left / limit) * 100}%` }} className={left < limit * 0.25 ? quiz.clockLow : undefined} /></span>
            <span className={quiz.clockText}>{`${Math.ceil(left / 1000)}s`}</span>
          </div>
        )}
        <h1 className={quiz.question}>{q.question_data.questions_text}</h1>
        {q.question_data.questions_image && (
          // eslint-disable-next-line @next/next/no-img-element
          <img className={quiz.questionImage} src={q.question_data.questions_image} alt="" />
        )}
        <AnswerArea type={q.question_type_data.question_type_local_identity} options={q.options_data} disabled={false}
          picked={picked} onPick={setPicked} text="" onText={() => {}} slider={0} onSlider={() => {}} onSend={answer}
          reveal={phase.kind === 'reveal' ? { correct: q.correct_options, correctText: null } : null} t={t} />
        {phase.kind === 'reveal' && <WhyNote explanation={q.explanation} source={q.source} t={t} />}
        {phase.kind === 'reveal' && (
          <button type="button" className={quiz.primary} onClick={next} autoFocus>
            {phase.i + 1 < total ? t('pr_next') : t('pr_see_score')}
          </button>
        )}
      </div>
    );
  } else {
    content = (
      <div className={styles.result}>
        <div className={styles.scoreCard}>
          <span className={styles.rowSub}>{round?.topic}</span>
          <h1 className={styles.score}>{t('pr_score', { n: String(right), total: String(total) })}</h1>
          <p className={styles.state}>{t('pp_done_body')}</p>
        </div>
        <div className={styles.actions}>
          {hasValidSession
            ? <Link className={styles.primary} href="/main">{t('pr_play_for_real')}</Link>
            : <Link className={styles.primary} href="/signup">{t('pp_sign_up')}</Link>}
          <button type="button" className={quiz.quiet} onClick={() => void start()}>{t('pr_again')}</button>
          <button type="button" className={quiz.quiet} onClick={() => void share()}>{copied ? t('pp_copied') : t('pp_beat_button')}</button>
        </div>
      </div>
    );
  }

  return (
    <main className={quiz.page} data-theme-mode={theme}>
      {header}
      <div className={quiz.body}>{content}</div>
    </main>
  );
}
