'use client';

import { use, useCallback, useEffect, useRef, useState } from 'react';
import { useRouter } from 'next/navigation';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { useOpen } from '@/lib/stacks/open-stack';
import { roundWords } from '@/lib/feed/feed-rules';
import { useShareAddress } from '@/lib/share/share-address';
import { shareLink } from '@/app/(public)/practise/share';
import { supabaseBrowser } from '@/lib/supabase/client';
import { useAwaitableRouter } from '@/hooks/useAwaitableRouter';
import PlayStage, { StageEnd, StageQuestion, StageResult, StageSaid, StageWait, runOf, stageLook, stageMarked, type StageLog } from '@/components/PlayStage/PlayStage';
import { CARD_MS, TimeUp, wait } from '@/components/PlayStage/Moment';
import actions from '@/styles/actions.module.css';
import AnswerArea, { QUESTION_TYPE, type AnswerData, type AnswerOption } from '../../quiz/answer-area';
import WhyNote from '../../quiz/why-note';
import TopicPicture from '@/components/TopicPicture/TopicPicture';
import { useDialog } from '@academix-admin/dialog-viewer';
import { dialogLayout } from '@/styles/dialog-layout';
import ReportAnswerForm from '../../main/shared/quiz-result-page/report-answer';
import { ForwardIcon } from '@/components/Icons/Icons';
import styles from './page.module.css';

/**
 * Practice (ACADEMIX_PLAN 5.4g, owner 22 Dec): the competition feel before any money. Solo, on the
 * same stage and clock as a live quiz, with questions you can practise without spoiling a paid game
 * (the practice bank and ones already yours, _quiz_04p). Right or wrong after each, with the right
 * answer to learn from; you move on when ready. At the end: your score, the streak kept (practice
 * counts toward streaks only), how you are doing in practice, and Play for real.
 */

type Question = {
  question_data: { questions_id: string; questions_image?: string | null; questions_text: string };
  options_data: AnswerOption[];
  question_time_data: { question_time_value: number };
  question_type_data: { question_type_local_identity: string };
};
type Reveal = { right: boolean; late: boolean; correct: string[]; correctText: string | null; explanation: string | null; source: string | null };
type Finished = {
  total: number; answered: number; correct: number; accuracy: number; average_ms: number; best_run: number;
  streak_status?: string | null; daily_streaks_details?: { daily_streaks_count?: number; daily_streaks_max?: number } | null;
};
type Stats = {
  rounds: number; accuracy: number; average_ms: number; best_run: number; rounds_this_week: number;
  strongest: { topic: { topics_id: string; topics_identity: string }; answered: number; accuracy: number }[];
};
type Phase =
  | { kind: 'between'; n: number; total: number }
  | { kind: 'loading' }
  | { kind: 'not_enough' }
  | { kind: 'answering'; q: Question; position: number; total: number; endsAt: number }
  | { kind: 'sending'; q: Question; position: number; total: number; endsAt: number }
  | { kind: 'reveal'; q: Question; position: number; total: number; reveal: Reveal }
  | { kind: 'finished'; result: Finished; stats: Stats | null }
  | { kind: 'error' };

const seconds = (ms: number) => (ms / 1000).toFixed(ms < 10000 ? 1 : 0);

export default function Practice({ params }: { params: Promise<{ topicId: string }> }) {
  const { topicId } = use(params);
  const { t, lang } = useLanguage();
  const { userData } = useUserData();
  const { games } = useOpen();
  const [copied, setCopied] = useState(false);
  useShareAddress(`/practise/${topicId}`, { username: userData?.usersUsername });
  const router = useRouter();
  const { replaceAndWait } = useAwaitableRouter();

  const [phase, setPhase] = useState<Phase>({ kind: 'loading' });
  const [topicName, setTopicName] = useState<string | null>(null);
  const [log, setLog] = useState<StageLog>({});
  const [picked, setPicked] = useState<string[]>([]);
  // 5.4e rule 4: Report this answer, from the reveal.
  const reportDialog = useDialog();
  const [reported, setReported] = useState<string[]>([]);
  const [text, setText] = useState('');
  const [slider, setSlider] = useState(0);
  const [now, setNow] = useState(Date.now());
  const round = useRef<string | null>(null);
  const signals = useRef({ left_app: 0, blur: 0, copy: 0, paste: 0 });
  const busy = useRef(false);

  // ── A round, one question at a time ──────────────────────────────────────────────────────────────
  const finish = useCallback(async () => {
    if (!round.current) return;
    setPhase({ kind: 'loading' });
    const { data: f, error } = await supabaseBrowser.rpc('practice_finish', { p_locale: lang, p_round_id: round.current });
    if (error || f?.status !== 'Practice.finished') { setPhase({ kind: 'error' }); return; }
    // Read after finishing, so this round is counted.
    const { data: stats } = await supabaseBrowser.rpc('practice_stats', { p_locale: lang });
    setPhase({ kind: 'finished', result: f as Finished, stats: stats?.status === 'PracticeStats.success' ? (stats as Stats) : null });
  }, [lang]);

  const next = useCallback(async (after?: { position: number; total: number }) => {
    if (busy.current || !round.current) return;
    busy.current = true;
    try {
      // The clock starts when the question is asked for: after its card.
      if (after && after.position < after.total) { setPhase({ kind: 'between', n: after.position + 1, total: after.total }); await wait(CARD_MS); }
      setPicked([]); setText('');
      signals.current = { left_app: 0, blur: 0, copy: 0, paste: 0 };
      const { data, error } = await supabaseBrowser.rpc('practice_next', { p_locale: lang, p_round_id: round.current });
      if (error || !data) { setPhase({ kind: 'error' }); return; }
      if (data.status === 'Practice.done') { await finish(); return; }
      if (data.status !== 'Question.served') { setPhase({ kind: 'error' }); return; }
      const q: Question = data.question;
      if (q.question_type_data.question_type_local_identity === QUESTION_TYPE.slider) setSlider(Number(q.options_data[0]?.options_min ?? 0));
      setPhase({ kind: 'answering', q, position: data.position, total: data.total, endsAt: Date.now() + (data.time_left_ms ?? q.question_time_data.question_time_value * 1000) });
    } finally {
      busy.current = false;
    }
  }, [lang, finish]);

  const start = useCallback(async () => {
    setPhase({ kind: 'loading' }); setLog({});
    const { data, error } = await supabaseBrowser.rpc('practice_start', { p_locale: lang, p_topic_id: topicId, p_count: 10 });
    if (error || !data) { setPhase({ kind: 'error' }); return; }
    setTopicName(data.topic?.topics_identity ?? '');
    if (data.status === 'Practice.not_enough') { setPhase({ kind: 'not_enough' }); return; }
    if (data.status !== 'Practice.ready') { setPhase({ kind: 'error' }); return; }
    round.current = data.practice_round_id;
    await next();
  }, [lang, topicId, next]);


  useEffect(() => {
    if (!userData) return;
    void start();
  }, [userData]);

  // The clock; time up sends no answer, and the right one is shown.
  useEffect(() => {
    if (phase.kind !== 'answering') return;
    const id = window.setInterval(() => setNow(Date.now()), 200);
    return () => window.clearInterval(id);
  }, [phase.kind]);

  const send = useCallback(async (optionData: AnswerData) => {
    if (phase.kind !== 'answering' || !round.current) return;
    const { q, position, total, endsAt } = phase;
    setPhase({ kind: 'sending', q, position, total, endsAt });
    const { data, error } = await supabaseBrowser.rpc('practice_answer', {
      p_locale: lang, p_round_id: round.current, p_position: position, p_options: optionData, p_signals: signals.current,
    });
    if (error || (data?.status !== 'Practice.answered' && data?.status !== 'Practice.already')) { setPhase({ kind: 'error' }); return; }
    const right = data.correct === true, marks = { ...log, [position - 1]: right };
    setLog(marks);
    stageMarked(right ? 'right' : optionData.length ? 'wrong' : 'timeUp', runOf(marks));
    setPhase({
      kind: 'reveal', q, position, total,
      reveal: { right, late: data.late === true, correct: data.correct_options ?? [], correctText: data.correct_text ?? null,
        explanation: data.explanation ?? null, source: data.source ?? null },
    });
  }, [phase, lang, log]);

  useEffect(() => {
    if (phase.kind === 'answering' && now >= phase.endsAt) void send([]);
  }, [now, phase, send]);

  // What the screen notices while a question is open, kept with the answer (as a live quiz).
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

  // ── Leaving: nothing is at stake, so no warning ──────────────────────────────────────────────────
  const leave = async () => {
    if (window.history.length > 1) { router.back(); return; }
    const r = await replaceAndWait('/main');
    if (!r.success) window.location.href = '/main';
  };

  const share = async (n: number, total: number) => {
    const how = await shareLink(`/practise/${topicId}`, t('pp_beat_me', { n: String(n), total: String(total), topic: topicName ?? '' }), userData?.usersUsername, { n, total });
    if (how === 'copied') { setCopied(true); window.setTimeout(() => setCopied(false), 2500); }
  };

  // ── Drawing ──────────────────────────────────────────────────────────────────────────────────────
  const open = phase.kind === 'answering' || phase.kind === 'sending' || phase.kind === 'reveal' ? phase : null;
  const between = phase.kind === 'between' ? phase : null;
  let content: React.ReactNode;
  if (phase.kind === 'loading' || phase.kind === 'between') content = <StageWait words={t('pr_loading')} />;
  else if (phase.kind === 'error') content = <StageEnd title={t('pr_error')}><button type="button" className={stageLook.go} onClick={() => void start()}>{t('try_again')}</button></StageEnd>;
  else if (phase.kind === 'not_enough') {
    content = (
      <StageEnd title={t('pr_none_title')}>
        <p>{t(games ? 'pr_none_body' : 'pp_none_body', { topic: topicName ?? '' })}</p>
        <button type="button" className={stageLook.go} onClick={() => void leave()}>{t(games ? 'pr_play_for_real' : 'pp_other_topics')}</button>
      </StageEnd>
    );
  } else if (phase.kind !== 'finished') {
    const q = phase.q, reveal = phase.kind === 'reveal' ? phase.reveal : null;
    const nothing = picked.length === 0 && !text && q.question_type_data.question_type_local_identity !== QUESTION_TYPE.slider;
    const words = reveal ? (reveal.right ? t('qp_right') : reveal.late || nothing ? t('qp_times_up') : t('pr_not_quite')) : '';
    content = (
      <>
        <StageQuestion id={q.question_data.questions_id} text={q.question_data.questions_text} image={q.question_data.questions_image}>
          <AnswerArea type={q.question_type_data.question_type_local_identity} options={q.options_data} disabled={phase.kind === 'sending'} picked={picked} onPick={setPicked}
            text={text} onText={setText} slider={slider} onSlider={setSlider} onSend={(d) => void send(d)}
            reveal={reveal ? { correct: reveal.correct, correctText: reveal.correctText } : null} t={t} />
          {reveal && (
            <WhyNote right={reveal.right} words={words} explanation={reveal.explanation} source={reveal.source} t={t}>
              <button type="button" className={stageLook.go} onClick={() => void next(phase)} autoFocus>
                {phase.position < phase.total ? t('pr_next') : t('pr_see_score')}
              </button>
              {reported.includes(q.question_data.questions_id)
                ? <p className={stageLook.source}>{t('ra_sent_short')}</p>
                : <button type="button" className={stageLook.report} onClick={() => reportDialog.open(
                    <ReportAnswerForm questionsId={q.question_data.questions_id} poolsId={null} questionText={q.question_data.questions_text} lang={lang} t={t}
                      onCancel={() => reportDialog.close()}
                      onDone={() => { reportDialog.close(); setReported((r) => [...r, q.question_data.questions_id]); }} />,
                  )}>{t('ra_open')}</button>}
            </WhyNote>
          )}
        </StageQuestion>
        {reveal && <StageSaid mark={reveal.right ? 'right' : 'wrong'} words={null} topic={topicName} />}
        {reveal && !reveal.right && (reveal.late || nothing) && <TimeUp brief />}
      </>
    );
  } else {
    const r = phase.result;
    const s = phase.stats;
    const streak = r.daily_streaks_details?.daily_streaks_count;
    const of = r.answered || r.total;
    content = (
      <StageResult topic={topicName} score={`${r.correct}/${of}`} words={t(roundWords(r.correct, of))} best={of > 0 && r.correct === of}>
        <div className={styles.result}>
          <div className={styles.figures}>
            <span><b>{r.accuracy}%</b>{t('pr_accuracy')}</span>
            <span><b>{seconds(r.average_ms)}s</b>{t('pr_speed')}</span>
            <span><b>{r.best_run}</b>{t('pr_best_run')}</span>
          </div>
          {r.streak_status === 'StreaksReward.success' && streak ? (
            <p className={styles.streak}>{t('pr_streak_kept', { n: String(streak) })}</p>
          ) : r.streak_status === 'StreaksReward.existing' ? (
            <p className={styles.streakQuiet}>{t('pr_streak_saved')}</p>
          ) : null}
          <div className={styles.actions}>
            {/* The friend it goes to plays the same topic with no account; "Play for real" only while paid games are open. */}
            <button type="button" className={actions.primary} onClick={() => void share(r.correct, of)}><ForwardIcon size={20} />{t(copied ? 'pp_copied' : 'pp_beat_button')}</button>
            <button type="button" className={actions.secondary} onClick={() => void start()}>{t('pr_again')}</button>
            <button type="button" className={styles.other} onClick={() => void leave()}>{t(games ? 'pr_play_for_real' : 'pp_other_topics')}</button>
          </div>
          {s && s.rounds > 0 && (
            <section className={styles.stats} aria-labelledby="pr-stats">
              <h2 id="pr-stats" className={styles.statsTitle}>{t('pr_stats_title')}</h2>
              <div className={styles.statRows}>
                <div><span>{t('pr_stats_rounds')}</span><b>{s.rounds_this_week}</b></div>
                <div><span>{t('pr_stats_accuracy')}</span><b>{s.accuracy}%</b></div>
                <div><span>{t('pr_stats_speed')}</span><b>{seconds(s.average_ms)}s</b></div>
                <div><span>{t('pr_stats_run')}</span><b>{s.best_run}</b></div>
              </div>
              {/* Only topics you are actually good at (half right or better). */}
              {s.strongest.some((x) => x.accuracy >= 50) && (
                <>
                  <h3 className={styles.statsSub}>{t('pr_stats_strongest')}</h3>
                  <ul className={styles.topics}>
                    {s.strongest.filter((x) => x.accuracy >= 50).map((x) => (
                      <li key={x.topic.topics_id}><TopicPicture topic={x.topic.topics_identity} size={36} /><span>{x.topic.topics_identity}</span><b>{x.accuracy}%</b></li>
                    ))}
                  </ul>
                </>
              )}
            </section>
          )}
          <p className={styles.note}>{t('pr_note')}</p>
        </div>
      </StageResult>
    );
  }

  return (
    <>
      <reportDialog.DialogViewer historyRoute="report-answer" buttons={[]} showCancel={false} closeOnBackdrop
        layoutProp={{ ...dialogLayout, margin: '16px', maxWidth: '460px', borderRadius: '16px' }} />
      <PlayStage
        topic={topicName} question={open && { id: open.q.question_data.questions_id, answers: open.q.options_data.map((o) => o.options_identity) }} title={topicName || t('pr_title')} badge={t('pr_badge')} between={between} playing={Boolean(open ?? between)} total={(open ?? between)?.total} at={open ? open.position - 1 : between ? between.n - 1 : -1} log={log}
        clock={open && open.kind !== 'reveal' ? { left: Math.max(0, open.endsAt - now), total: open.q.question_time_data.question_time_value * 1000 } : null}
        endsAt={phase.kind === 'answering' ? phase.endsAt : null} onLeave={() => void leave()} leaveLabel={t('pr_leave')}
      >
        {content}
      </PlayStage>
    </>
  );
}
