'use client';

import { use, useCallback, useEffect, useRef, useState } from 'react';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { QuizPool, BackendQuizPool } from '@/models/user-display-quiz-topic-model';
import { useAwaitableRouter } from '@/hooks/useAwaitableRouter';
import { useDialog } from '@academix-admin/dialog-viewer';
import { dialogLayout } from '@/styles/dialog-layout';
import PlayStage, { StageEnd, StageQuestion, StageResult, StageSaid, StageWait, runOf, stageLook, stageMarked, type StageLog, type StageMark } from '@/components/PlayStage/PlayStage';
import { CARD_MS, wait } from '@/components/PlayStage/Moment';
import actions from '@/styles/actions.module.css';
import { QuizResultBody } from '../../main/shared/quiz-result-page/quiz-result-body';
import { usePlayAgainIntent } from '@/lib/stacks/quiz-intent-stack';
import { useActiveQuiz } from '@/lib/stacks/active-quiz-stack';
import { countdown } from '../../main/quiz-stack/quiz-page/pool-status';
import styles from './page.module.css';
import { askQuestion, sendAnswer } from '@/lib/play/answer-service';
import AnswerArea, { AnswerPlaces, QUESTION_TYPE, type AnswerOption } from '../answer-area';
import SittingLine from '../sitting-line';

/**
 * Answering a quiz (5.4c items 9-10, 22 Dec), on the server's one-question-at-a-time flow (_quiz_03,
 * the Academix Proctoring Model in ACADEMIX_PLAN 5.4f): the question first, its options after the
 * reading time, a clock per question from the moment they show, every type of answer, a moment of
 * right or wrong after each, then the end: wait for everyone, then the result and Play again. While a
 * question is open the screen notes leaving the app or tab, focus loss and copy or paste, and sends
 * that with the answer (the score and any review are the server's). Drawn on the play stage (26 Dec): the
 * topic's picture and beat, and the answer marked where it was tapped. The plain page before it is in
 * _unused/academix-web/play-screens-v2.
 */

type Question = {
  pools_question_id: string;
  question_data: { questions_id: string; questions_image?: string | null; questions_text: string };
  question_time_data: { question_time_value: number };
  question_type_data: { question_type_identity?: string; question_type_local_identity: string };
};
/** What became of an answer: 'saved' = the server has it but its mark was lost on the way. */
type Mark = StageMark;
type Phase =
  | { kind: 'between'; n: number; total: number }
  | { kind: 'loading' }
  | { kind: 'reading'; q: Question; position: number; total: number }
  | { kind: 'answering'; q: Question; position: number; total: number; options: Option[]; endsAt: number }
  | { kind: 'sending'; q: Question; position: number; total: number; options: Option[]; endsAt: number }
  | { kind: 'feedback'; mark: Mark; q: Question; position: number; total: number; options: Option[] }
  | { kind: 'done'; answered: number; total: number }
  | { kind: 'result' }
  | { kind: 'closed' }
  | { kind: 'error' };

type NextQuestion = { status: string; answered: number; total: number; question: Question; position: number; reveal_in_ms?: number };
type Reveal = { status: string; wait_ms?: number; options_data?: AnswerOption[]; time_left_ms?: number };

/** Sending for longer than this says so, so a slow network never looks like a frozen screen. */
const SLOW_AFTER_MS = 2500;
const MARK_WORDS: Record<Mark, string> = { right: 'qp_right', wrong: 'qp_wrong', saved: 'qp_saved', timeUp: 'qp_times_up', notSent: 'qp_not_sent' };

const TYPE = QUESTION_TYPE;
type Option = AnswerOption;

export default function Quiz({ params }: { params: Promise<{ poolsId: string }> }) {
  const { poolsId } = use(params);
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const { replaceAndWait } = useAwaitableRouter();
  const [, setPlayAgain] = usePlayAgainIntent();
  const leaveDialog = useDialog();

  const [phase, setPhase] = useState<Phase>({ kind: 'loading' });
  const [pool, setPool] = useState<QuizPool | null>(null);
  const [topicId, setTopicId] = useState<string | null>(null);
  const [picked, setPicked] = useState<string[]>([]);
  const [text, setText] = useState('');
  const [slider, setSlider] = useState<number>(0);
  const [now, setNow] = useState(Date.now());
  const [slow, setSlow] = useState(false);
  const [log, setLog] = useState<StageLog>({});
  // The topic's name, for its picture and beat: from the game they are in, kept once it is over.
  const [active] = useActiveQuiz(lang);
  const [topicName, setTopicName] = useState<string | null>(null);
  useEffect(() => { if (active?.quizPool?.poolsId === poolsId && active.topicsIdentity) setTopicName(active.topicsIdentity); }, [active, poolsId]);
  const signals = useRef({ left_app: 0, blur: 0, copy: 0, paste: 0 });
  const busy = useRef(false);

  // ── The pool (its clock, whether it is still open, when results are in) ─────────────────────────
  const readPool = useCallback(async (): Promise<QuizPool | null> => {
    const data = await askQuestion<{ status: string; pools_quiz: BackendQuizPool & { topics_id?: string } }>('result_quiz_pool_update', { p_locale: lang, p_pool_id: poolsId });
    if (data?.status !== 'Pool.allowed') return null;
    const p = new QuizPool(data.pools_quiz);
    setPool(p);
    setTopicId(data.pools_quiz?.topics_id ?? null);
    return p;
  }, [lang, poolsId]);

  useEffect(() => {
    const channel = supabaseBrowser
      .channel(`quiz-play:${poolsId}`)
      .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'pools_table', filter: `pools_id=eq.${poolsId}` },
        (payload) => setPool(new QuizPool(payload.new as BackendQuizPool)))
      .subscribe((status) => { if (status === 'SUBSCRIBED') void readPool(); });
    return () => { void supabaseBrowser.removeChannel(channel); };
  }, [poolsId, readPool]);

  // The result is in once the pool is completed (Realtime brings the change).
  useEffect(() => {
    if (pool?.poolsCompletedAt && (phase.kind === 'done' || phase.kind === 'closed')) setPhase({ kind: 'result' });
  }, [pool?.poolsCompletedAt, phase.kind]);

  // ── One question at a time ───────────────────────────────────────────────────────────────────────
  const next = useCallback(async (after?: { position: number; total: number }) => {
    if (busy.current) return;
    busy.current = true;
    try {
      // The question is only asked for after its card, so no reading or answering time is spent on it.
      if (after && after.position < after.total) { setPhase({ kind: 'between', n: after.position + 1, total: after.total }); await wait(CARD_MS); }
      setPicked([]); setText('');
      signals.current = { left_app: 0, blur: 0, copy: 0, paste: 0 };
      const data = await askQuestion<NextQuestion>('quiz_next_question', { p_locale: lang, p_pool_id: poolsId });
      if (!data) { setPhase({ kind: 'error' }); return; }
      if (data.status === 'Quiz.done') { setPhase({ kind: 'done', answered: data.answered, total: data.total }); return; }
      if (data.status !== 'Question.served') {
        const p = await readPool();
        setPhase(p?.poolsCompletedAt ? { kind: 'result' } : { kind: 'closed' });
        return;
      }
      const q: Question = data.question;
      setPhase({ kind: 'reading', q, position: data.position, total: data.total });
      window.setTimeout(() => { void reveal(q, data.position, data.total); }, Math.max(0, data.reveal_in_ms ?? 0));
    } finally {
      busy.current = false;
    }
  }, [lang, poolsId, readPool]);

  const reveal = useCallback(async (q: Question, position: number, total: number) => {
    const data = await askQuestion<Reveal>('quiz_reveal_options', { p_locale: lang, p_pools_question_id: q.pools_question_id });
    if (!data) { setPhase({ kind: 'error' }); return; }
    if (data.status === 'Options.too_soon') {
      window.setTimeout(() => { void reveal(q, position, total); }, Math.max(100, data.wait_ms ?? 300));
      return;
    }
    if (data.status !== 'Options.ready') { await next(); return; }
    const options: Option[] = data.options_data ?? [];
    const first = options[0];
    if (q.question_type_data.question_type_local_identity === TYPE.slider && first) setSlider(Number(first.options_min ?? 0));
    setPhase({ kind: 'answering', q, position, total, options, endsAt: Date.now() + (data.time_left_ms ?? q.question_time_data.question_time_value * 1000) });
  }, [lang, next]);

  useEffect(() => {
    if (!userData) return;
    void (async () => {
      const p = await readPool();
      if (!p) { setPhase({ kind: 'error' }); return; }
      if (p.poolsCompletedAt) { setPhase({ kind: 'result' }); return; }
      await next();
    })();
  }, [userData]);

  // The clock: redraw a few times a second while a question is open; time up moves on (the server
  // records the miss).
  useEffect(() => {
    if (phase.kind !== 'answering') return;
    const id = window.setInterval(() => setNow(Date.now()), 200);
    return () => window.clearInterval(id);
  }, [phase.kind]);
  useEffect(() => {
    if (phase.kind === 'answering' && now >= phase.endsAt) {
      const { q, position, total, options } = phase;
      setPhase({ kind: 'feedback', mark: 'timeUp', q, position, total, options });
      setLog((l) => ({ ...l, [position - 1]: false }));
      stageMarked('timeUp', 0);
      window.setTimeout(() => { void next({ position, total }); }, 3500 - CARD_MS);
    }
  }, [now, phase, next]);

  // What the screen notices while a question is open (APM behavioural layer): sent with the answer.
  useEffect(() => {
    const onVis = () => { if (document.hidden) signals.current.left_app += 1; };
    const onBlur = () => { signals.current.blur += 1; };
    const onCopy = () => { signals.current.copy += 1; };
    const onPaste = () => { signals.current.paste += 1; };
    document.addEventListener('visibilitychange', onVis);
    window.addEventListener('blur', onBlur);
    document.addEventListener('copy', onCopy);
    document.addEventListener('paste', onPaste);
    return () => {
      document.removeEventListener('visibilitychange', onVis);
      window.removeEventListener('blur', onBlur);
      document.removeEventListener('copy', onCopy);
      document.removeEventListener('paste', onPaste);
    };
  }, []);

  const send = useCallback(async (optionData: { options_id: string; options_identity: string }[]) => {
    if (phase.kind !== 'answering' || optionData.length === 0) return;
    const { q, position, total, options } = phase;
    setPhase({ ...phase, kind: 'sending' });
    const slowly = window.setTimeout(() => setSlow(true), SLOW_AFTER_MS);
    const outcome = await sendAnswer({
      p_locale: lang,
      p_submission: {
        pools_question_id: q.pools_question_id,
        time_taken: ((q.question_time_data.question_time_value * 1000 - Math.max(0, phase.endsAt - Date.now())) / 1000).toFixed(3),
        option_data: optionData,
        signals: signals.current,
      },
    }, phase.endsAt);
    window.clearTimeout(slowly);
    setSlow(false);
    if (outcome.kind === 'closed') { await next(); return; }
    const mark: Mark = outcome.kind === 'notSent' ? 'notSent' : outcome.right === null ? 'saved' : outcome.right ? 'right' : 'wrong';
    const marks = { ...log, [position - 1]: mark === 'right' ? true : mark === 'saved' ? null : false };
    setLog(marks);
    stageMarked(mark, runOf(marks));
    setPhase({ kind: 'feedback', mark, q, position, total, options });
    window.setTimeout(() => { void next({ position, total }); }, mark === 'notSent' ? 2500 : 900);
  }, [phase, lang, next, log]);

  // ── Leaving ──────────────────────────────────────────────────────────────────────────────────────
  const leave = async () => {
    leaveDialog.close();
    const r = await replaceAndWait('/main');
    if (!r.success) window.location.href = '/main';
  };
  const playAgain = async () => {
    if (topicId) setPlayAgain(topicId);
    await leave();
  };
  const onBack = () => {
    // Nothing left to miss once everything is answered: leave without the warning.
    if (phase.kind === 'result' || phase.kind === 'closed' || phase.kind === 'error' || phase.kind === 'done') void leave();
    else leaveDialog.open();
  };

  // ── Drawing ──────────────────────────────────────────────────────────────────────────────────────
  const poolLeft = pool?.poolsJobEndAt ? Math.max(0, Math.floor((new Date(pool.poolsJobEndAt).getTime() - now) / 1000)) : 0;
  useEffect(() => {
    if (phase.kind !== 'done' && phase.kind !== 'closed') return;
    const id = window.setInterval(() => setNow(Date.now()), 1000);
    return () => window.clearInterval(id);
  }, [phase.kind]);

  const topic = topicName ?? (phase.kind === 'loading' ? null : '');
  const open = 'q' in phase ? phase : null, between = phase.kind === 'between' ? phase : null;
  let content: React.ReactNode;
  if (phase.kind === 'loading' || phase.kind === 'between') content = <StageWait words={t('loading_quiz')} />;
  else if (phase.kind === 'error') {
    content = <StageEnd title={t('quiz_loading_error')}><button type="button" className={stageLook.go} onClick={() => { setPhase({ kind: 'loading' }); void next(); }}>{t('try_again')}</button></StageEnd>;
  } else if ((phase.kind === 'done' || phase.kind === 'closed') && pool?.poolsJob === 'PoolJob.cancelled') {
    // _quiz_09: nobody picked an answer, so nobody won and the entries are back.
    content = (
      <StageEnd title={t('aq_nobody_title')}>
        <p role="status">{t('aq_cancel_nobody')}</p>
        <button type="button" className={stageLook.go} onClick={() => void playAgain()}>{t('qp_play_again')}</button>
        <button type="button" className={stageLook.soft} onClick={() => void leave()}>{t('qp_back_to_quizzes')}</button>
      </StageEnd>
    );
  } else if (phase.kind === 'done' || phase.kind === 'closed') {
    content = (
      <StageEnd title={phase.kind === 'done' ? t('qp_done_title') : t('qp_closed_title')}>
        <p>{phase.kind === 'done' ? t('qp_done_body', { n: String(phase.answered), total: String(phase.total) }) : t('qp_closed_body')}</p>
        {poolLeft > 0 && pool?.poolsJob === 'PoolJob.pool_period'
          ? <><p>{t('qp_results_in')}</p><span className={stageLook.count}>{countdown(poolLeft)}</span></>
          : <p role="status">{t('qp_working_out')}</p>}
        <button type="button" className={stageLook.soft} onClick={() => void leave()}>{t('qp_back_to_quizzes')}</button>
      </StageEnd>
    );
  } else if (phase.kind === 'result') {
    content = (
      <StageResult topic={topic}>
        <QuizResultBody
          poolsId={poolsId}
          actions={
            <div className={styles.again}>
              <SittingLine />
              <button type="button" className={actions.primary} onClick={() => void playAgain()}>{t('qp_play_again')}</button>
              <button type="button" className={actions.secondary} onClick={() => void leave()}>{t('qp_another_topic')}</button>
            </div>
          }
        />
      </StageResult>
    );
  } else {
    const { q } = phase, type = q.question_type_data.question_type_local_identity;
    const mark = phase.kind === 'feedback' ? phase.mark : null;
    content = (
      <>
        <StageQuestion id={q.pools_question_id} text={q.question_data.questions_text} image={q.question_data.questions_image}>
          {phase.kind === 'reading' ? (
            <><p className={stageLook.hint} role="status">{t('qp_reading')}</p><AnswerPlaces type={type} /></>
          ) : (
            <AnswerArea type={type} options={phase.options} disabled={phase.kind !== 'answering'} picked={picked} onPick={setPicked}
              text={text} onText={setText} slider={slider} onSlider={setSlider} onSend={(d) => void send(d)} t={t}
              mark={mark === 'right' || mark === 'wrong' ? mark : null} />
          )}
          {phase.kind === 'sending' && slow && <p className={stageLook.hint} role="status">{t('qp_sending_slow')}</p>}
        </StageQuestion>
        {mark && <StageSaid mark={mark} words={t(MARK_WORDS[mark])} topic={topic} />}
      </>
    );
  }
  const limit = open ? open.q.question_time_data.question_time_value * 1000 : 0;

  return (
    <>
      <PlayStage
        topic={topic} question={open && { id: open.q.question_data.questions_id, answers: null }} title={topicName ?? t('qp_title')} between={between} playing={Boolean(open ?? between)} total={(open ?? between)?.total} at={open ? open.position - 1 : between ? between.n - 1 : -1} log={log}
        clock={!open || open.kind === 'feedback' ? null : { left: open.kind === 'reading' ? limit : Math.max(0, open.endsAt - now), total: limit }}
        endsAt={phase.kind === 'answering' ? phase.endsAt : null} onLeave={onBack} leaveLabel={t('qp_leave')}
      >
        {content}
      </PlayStage>
      <leaveDialog.DialogViewer
        historyRoute="quiz-play-leave"
        title={t('qp_leave_title')}
        message={t('qp_leave_body')}
        buttons={[
          { text: t('qp_keep_playing'), variant: 'secondary', onClick: () => leaveDialog.close() },
          { text: t('qp_leave'), variant: 'danger', onClick: () => void leave() },
        ]}
        showCancel={false}
        closeOnBackdrop
        layoutProp={{ ...dialogLayout, margin: '16px', maxWidth: '420px', borderRadius: '16px' }}
      />
    </>
  );
}
