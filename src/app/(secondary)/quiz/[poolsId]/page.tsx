'use client';

import { use, useCallback, useEffect, useRef, useState } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { QuizPool, BackendQuizPool } from '@/models/user-display-quiz-topic-model';
import { useAwaitableRouter } from '@/hooks/useAwaitableRouter';
import { useDialog } from '@academix-admin/dialog-viewer';
import { dialogLayout } from '@/styles/dialog-layout';
import LoadingView from '@/components/LoadingView/LoadingView';
import ErrorView from '@/components/ErrorView/ErrorView';
import { QuizResultBody } from '../../main/shared/quiz-result-page/quiz-result-body';
import { usePlayAgainIntent } from '@/lib/stacks/quiz-intent-stack';
import { countdown } from '../../main/quiz-stack/quiz-page/pool-status';
import styles from './page.module.css';

/**
 * Answering a quiz (5.4c items 9-10, 22 Dec), on the server's one-question-at-a-time flow (_quiz_03,
 * the Academix Proctoring Model in ACADEMIX_PLAN 5.4f): the question first, its options after the
 * reading time, a clock per question from the moment they show, every type of answer, a moment of
 * right or wrong after each, then the end: wait for everyone, then the result and Play again. While a
 * question is open the screen notes leaving the app or tab, focus loss and copy or paste, and sends
 * that with the answer (the score and any review are the server's). The old page (all questions at
 * once, a side drawer, a tracker) is in _unused/academix-web/quiz-play-v1.
 */

type Option = {
  options_id: string;
  options_identity: string;
  options_image?: string | null;
  options_min?: number | null;
  options_max?: number | null;
  options_unit?: string | null;
};
type Question = {
  pools_question_id: string;
  question_data: { questions_id: string; questions_image?: string | null; questions_text: string };
  question_time_data: { question_time_value: number };
  question_type_data: { question_type_identity?: string; question_type_local_identity: string };
};
type Phase =
  | { kind: 'loading' }
  | { kind: 'reading'; q: Question; position: number; total: number }
  | { kind: 'answering'; q: Question; position: number; total: number; options: Option[]; endsAt: number }
  | { kind: 'sending'; q: Question; position: number; total: number; options: Option[]; endsAt: number }
  | { kind: 'feedback'; right: boolean | null; position: number; total: number }
  | { kind: 'done'; answered: number; total: number }
  | { kind: 'result' }
  | { kind: 'closed' }
  | { kind: 'error' };

const TYPE = {
  one: 'QuestionType.one_choice',
  tf: 'QuestionType.true_false',
  many: 'QuestionType.multiple_choice',
  slider: 'QuestionType.slider',
  gap: 'QuestionType.fill_gap',
};

export default function Quiz({ params }: { params: Promise<{ poolsId: string }> }) {
  const { poolsId } = use(params);
  const { theme } = useTheme();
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
  const signals = useRef({ left_app: 0, blur: 0, copy: 0, paste: 0 });
  const busy = useRef(false);

  // ── The pool (its clock, whether it is still open, when results are in) ─────────────────────────
  const readPool = useCallback(async (): Promise<QuizPool | null> => {
    const { data, error } = await supabaseBrowser.rpc('result_quiz_pool_update', { p_locale: lang, p_pool_id: poolsId });
    if (error || data?.status !== 'Pool.allowed') return null;
    const p = new QuizPool(data.pools_quiz as BackendQuizPool);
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
  const next = useCallback(async () => {
    if (busy.current) return;
    busy.current = true;
    try {
      setPicked([]); setText('');
      signals.current = { left_app: 0, blur: 0, copy: 0, paste: 0 };
      const { data, error } = await supabaseBrowser.rpc('quiz_next_question', { p_locale: lang, p_pool_id: poolsId });
      if (error) { setPhase({ kind: 'error' }); return; }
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
    const { data, error } = await supabaseBrowser.rpc('quiz_reveal_options', { p_locale: lang, p_pools_question_id: q.pools_question_id });
    if (error) { setPhase({ kind: 'error' }); return; }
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
      setPhase({ kind: 'feedback', right: null, position: phase.position, total: phase.total });
      window.setTimeout(() => { void next(); }, 3500);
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
    const { q, position, total } = phase;
    setPhase({ ...phase, kind: 'sending' });
    const { data, error } = await supabaseBrowser.rpc('submit_question_tracker', {
      p_locale: lang,
      p_submission: {
        pools_question_id: q.pools_question_id,
        time_taken: ((q.question_time_data.question_time_value * 1000 - Math.max(0, phase.endsAt - Date.now())) / 1000).toFixed(3),
        option_data: optionData,
        signals: signals.current,
      },
    });
    const ok = !error && (data?.status === 'Submission.success' || data?.status === 'Submission.duplicate');
    const right = ok && data?.question_status ? data.question_status === 'Question.completed' : null;
    setPhase({ kind: 'feedback', right, position, total });
    window.setTimeout(() => { void next(); }, 800);
  }, [phase, lang, next]);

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

  const header = (
    <header className={styles.bar}>
      <button type="button" className={styles.back} onClick={onBack} aria-label={t('qp_leave')}>
        <svg width="20" height="20" viewBox="0 0 24 24" aria-hidden="true"><path d="M15 6l-6 6 6 6" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
      </button>
      <span className={styles.barTitle}>
        {'position' in phase ? t('qp_position', { n: String(phase.position), total: String(phase.total) }) : t('qp_title')}
      </span>
      <span className={styles.barEnd} />
    </header>
  );

  const progress = 'position' in phase ? (
    <div className={styles.steps} aria-hidden="true">
      {Array.from({ length: phase.total }, (_, i) => (
        <i key={i} className={i < phase.position - 1 ? styles.stepDone : i === phase.position - 1 ? styles.stepNow : undefined} />
      ))}
    </div>
  ) : null;

  let content: React.ReactNode;
  if (phase.kind === 'loading') content = <LoadingView text={t('loading_quiz')} />;
  else if (phase.kind === 'error') content = <ErrorView text={t('quiz_loading_error')} buttonText={t('try_again')} onButtonClick={() => { setPhase({ kind: 'loading' }); void next(); }} />;
  else if (phase.kind === 'reading' || phase.kind === 'answering' || phase.kind === 'sending') {
    const q = phase.q;
    const type = q.question_type_data.question_type_local_identity;
    const options = phase.kind === 'reading' ? [] : phase.options;
    const total = q.question_time_data.question_time_value * 1000;
    const left = phase.kind === 'reading' ? total : Math.max(0, phase.endsAt - now);
    const sending = phase.kind === 'sending';
    content = (
      <div className={styles.play}>
        {progress}
        <div className={styles.clock} aria-hidden={phase.kind === 'reading'}>
          <span className={styles.clockBar}><i style={{ width: `${(left / total) * 100}%` }} className={left < total * 0.25 ? styles.clockLow : undefined} /></span>
          <span className={styles.clockText}>{phase.kind === 'reading' ? t('qp_read') : `${Math.ceil(left / 1000)}s`}</span>
        </div>
        <h1 className={styles.question}>{q.question_data.questions_text}</h1>
        {q.question_data.questions_image && (
          // eslint-disable-next-line @next/next/no-img-element
          <img className={styles.questionImage} src={q.question_data.questions_image} alt="" />
        )}
        {phase.kind === 'reading' ? (
          <p className={styles.hint}>{t('qp_reading')}</p>
        ) : type === TYPE.slider ? (
          <div className={styles.sliderBox}>
            <span className={styles.sliderValue}>{slider}{options[0]?.options_unit ? ` ${options[0].options_unit}` : ''}</span>
            <input type="range" className={styles.slider} min={options[0]?.options_min ?? 0} max={options[0]?.options_max ?? 100}
              value={slider} onChange={(e) => setSlider(Number(e.target.value))} disabled={sending} aria-label={t('qp_pick_value')} />
            <button type="button" className={styles.primary} disabled={sending || !options[0]}
              onClick={() => send([{ options_id: options[0].options_id, options_identity: String(slider) }])}>{t('qp_submit')}</button>
          </div>
        ) : type === TYPE.gap ? (
          <form className={styles.gapBox} onSubmit={(e) => { e.preventDefault(); if (options[0] && text.trim()) void send([{ options_id: options[0].options_id, options_identity: text.trim() }]); }}>
            <input className={styles.gapInput} value={text} onChange={(e) => setText(e.target.value)} disabled={sending}
              placeholder={t('qp_type_answer')} autoFocus autoComplete="off" autoCorrect="off" spellCheck={false} />
            <button type="submit" className={styles.primary} disabled={sending || !text.trim()}>{t('qp_submit')}</button>
          </form>
        ) : (
          <div className={styles.options} role={type === TYPE.many ? 'group' : 'radiogroup'}>
            {options.map((o, i) => {
              const on = picked.includes(o.options_id);
              return (
                <button key={o.options_id} type="button" disabled={sending}
                  className={on ? `${styles.option} ${styles.optionOn}` : styles.option}
                  role={type === TYPE.many ? 'checkbox' : 'radio'} aria-checked={on}
                  onClick={() => {
                    if (type === TYPE.many) setPicked(on ? picked.filter((x) => x !== o.options_id) : [...picked, o.options_id]);
                    else { setPicked([o.options_id]); void send([{ options_id: o.options_id, options_identity: o.options_identity }]); }
                  }}>
                  <span className={styles.optionKey}>{String.fromCharCode(65 + i)}</span>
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
            {type === TYPE.many && (
              <button type="button" className={styles.primary} disabled={sending || picked.length === 0}
                onClick={() => send(options.filter((o) => picked.includes(o.options_id)).map((o) => ({ options_id: o.options_id, options_identity: o.options_identity })))}>
                {t('qp_submit')}
              </button>
            )}
          </div>
        )}
        {type === TYPE.many && phase.kind !== 'reading' && <p className={styles.hint}>{t('qp_pick_all')}</p>}
      </div>
    );
  } else if (phase.kind === 'feedback') {
    content = (
      <div className={styles.play}>
        {progress}
        <div className={styles.feedback} role="status">
          <span className={phase.right === true ? `${styles.mark} ${styles.markRight}` : phase.right === false ? `${styles.mark} ${styles.markWrong}` : styles.mark} aria-hidden="true">
            {phase.right === true ? '✓' : phase.right === false ? '✕' : '…'}
          </span>
          <p className={styles.feedbackText}>{phase.right === true ? t('qp_right') : phase.right === false ? t('qp_wrong') : t('qp_times_up')}</p>
          <p className={styles.hint}>{phase.position < phase.total ? t('qp_next_coming') : t('qp_last_done')}</p>
        </div>
      </div>
    );
  } else if (phase.kind === 'done' || phase.kind === 'closed') {
    content = (
      <div className={styles.end}>
        <h1 className={styles.endTitle}>{phase.kind === 'done' ? t('qp_done_title') : t('qp_closed_title')}</h1>
        <p className={styles.endBody}>{phase.kind === 'done' ? t('qp_done_body', { n: String(phase.answered), total: String(phase.total) }) : t('qp_closed_body')}</p>
        {poolLeft > 0 && pool?.poolsJob === 'PoolJob.pool_period' && (
          <div className={styles.endClock}>
            <span className={styles.endClockLabel}>{t('qp_results_in')}</span>
            <span className={styles.endClockValue}>{countdown(poolLeft)}</span>
          </div>
        )}
        {(poolLeft <= 0 || pool?.poolsJob !== 'PoolJob.pool_period') && <p className={styles.hint}>{t('qp_working_out')}</p>}
        <button type="button" className={styles.quiet} onClick={() => void leave()}>{t('qp_back_to_quizzes')}</button>
      </div>
    );
  } else {
    content = (
      <div className={styles.resultWrap}>
        <QuizResultBody
          poolsId={poolsId}
          actions={
            <div className={styles.again}>
              <button type="button" className={styles.primary} onClick={() => void playAgain()}>{t('qp_play_again')}</button>
              <button type="button" className={styles.quiet} onClick={() => void leave()}>{t('qp_another_topic')}</button>
            </div>
          }
        />
      </div>
    );
  }

  return (
    <main className={styles.page} data-theme-mode={theme}>
      {header}
      <div className={styles.body}>{content}</div>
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
    </main>
  );
}
