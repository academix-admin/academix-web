'use client';

import { useEffect, useRef, useState } from 'react';
import { useIsActiveStack, useIsTop, useNav, useNavTitle } from '@academix-admin/navigation-stack';
import { useToast } from '@academix-admin/toast';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { useSharePlayModel } from '@/app/(public)/q/[code]/useSharePlayModel';
import FeedScene, { hotOf } from '@/components/FeedScene/FeedScene';
import PageLoading from '@/components/Skeleton/PageLoading';
import { CheckIcon, CloseIcon, ShieldIcon } from '@/components/Icons/Icons';
import actions from '@/styles/actions.module.css';
import { feedService } from '@/lib/feed/feed-service';
import { feedSound } from '@/lib/feed/feed-sound';
import { sendQuiz } from '@/lib/feed/feed-share';
import type { FeedAnswer, FeedQuiz } from '@/lib/feed/feed-rules';
import type { ShareStep } from '@/lib/share/share-service';
import { useFeedQuiz } from '@/lib/stacks/feed-stack';
import Burst from '../quiz-feed/burst';
import styles from '../quiz-feed/quiz-feed.module.css';

/** How long a marked answer stays before the next question. */
const SHOW_MS = 900;

/** A whole quiz from the feed. Its clock, marks and place on the board are the shared quiz's own (share_start, share_answer). */
export default function FeedPlay({ quizId }: { quizId: string }) {
  const { t, lang } = useLanguage();
  const nav = useNav();
  const { opened, reload } = useFeedQuiz(quizId, lang);
  useNavTitle(opened.data?.quiz.title ?? t('page_title_quiz'));
  if (opened.state === 'loading') return <PageLoading card onRetry={reload} />;
  if (!opened.data) {
    return (
      <div className={styles.game1}><div className={styles.stage}><div className={styles.end}>
        <h2>{t('fd_gone')}</h2><p>{t('fd_gone_body')}</p>
        <div><button type="button" className={actions.primary} onClick={reload}>{t('try_again')}</button><button type="button" className={styles.quiet} onClick={() => nav.pop()}>{t('fd_back')}</button></div>
      </div></div></div>
    );
  }
  return <Playing quiz={opened.data.quiz} answers={opened.data.answers} onAsked={reload} />;
}

function Playing({ quiz, answers, onAsked }: { quiz: FeedQuiz; answers: FeedAnswer[]; onAsked: () => void }) {
  const { t } = useLanguage();
  const nav = useNav();
  const toast = useToast();
  const { userData } = useUserData();
  const m = useSharePlayModel(quiz.code);
  // The shield, asked for by the maker; what it says next is the server's own answer.
  const [asking, setAsking] = useState(false);
  const ask = async () => {
    setAsking(true); const r = await feedService.ask(quiz.id); setAsking(false);
    if (r.ok) onAsked(); else toast.show({ id: 'fd-ask', tone: 'error', message: t(r.error === 'Feed.ask_later' ? 'fd_ask_later' : 'fd_not_saved') });
  };
  const onTop = useIsTop(), onStack = useIsActiveStack();
  const visible = onTop && onStack;
  const hot = hotOf(quiz.scene);
  const [marked, setMarked] = useState<{ step: ShareStep; option: string } | null>(null);   // the answer just given, on show
  const [log, setLog] = useState<Record<number, boolean>>({});
  const began = useRef(false);
  const answerOf = (id: string) => answers.find((a) => a.id === id)?.correct;

  // Straight in: they already chose to play.
  const attempt = m.quiz.data?.me?.attempt, mine = quiz.maker.me;
  useEffect(() => {
    if (began.current || !m.quiz.data || attempt || mine) return;
    began.current = true;
    void feedService.mark(quiz.id, 'play');
    void m.pressPlay();
  }, [m.quiz.data, attempt, mine]);

  useEffect(() => {
    if (!visible) return;
    feedSound.init(); feedSound.play(quiz.beat);
    const hide = () => feedSound.sleep(document.hidden);
    document.addEventListener('visibilitychange', hide);
    return () => { feedSound.stop(); document.removeEventListener('visibilitychange', hide); };
  }, [visible, quiz.beat]);

  const step = marked?.step ?? (m.play.phase === 'playing' ? m.play.step : null);
  const right = Object.values(log).filter(Boolean).length;
  useEffect(() => { if (visible) feedSound.combo(Math.min(3, right + 1)); }, [visible, right]);

  // The last four seconds are heard. A question left unanswered shows as missed.
  const live = !marked && m.play.phase === 'playing' ? m.play.step : null;
  const before = useRef<number | null>(null);
  useEffect(() => {
    const id = live ? live.index : null;
    const old = before.current;
    if (old !== null && id !== null && old !== id) setLog((l) => (old in l ? l : { ...l, [old]: false }));
    if (id !== null) before.current = id;
    if (!live || !m.deadline || !visible) return;
    const timers = [4, 3, 2, 1].map((s) => window.setTimeout(() => { feedSound.hurry(true); feedSound.tick(); }, Math.max(0, m.deadline! - Date.now() - s * 1000)));
    return () => { timers.forEach(window.clearTimeout); feedSound.hurry(false); };
  }, [live?.question.id, m.deadline, visible]);

  const choose = (option: string) => {
    if (!live || m.busy) return;
    const ok = answerOf(live.question.id) === option;
    setMarked({ step: live, option });
    setLog((l) => ({ ...l, [live.index]: ok }));
    if (ok) feedSound.right(right + 1); else feedSound.wrong();
    try { navigator.vibrate?.(ok ? 18 : [30, 40, 30]); } catch { /* not allowed */ }
    void m.answer(option);
    window.setTimeout(() => setMarked(null), SHOW_MS);
  };
  const send = async (words: string) => {
    const r = await sendQuiz({ code: quiz.code, words, username: userData?.usersUsername });
    if (r === 'copied') toast.show({ id: 'fd-copied', tone: 'success', message: t('share_copied') });
    if (r) void feedService.mark(quiz.id, 'share');
  };

  const total = answers.length;
  const result = !marked && m.play.phase === 'result' ? m.play.result : null;
  const nothing = !step && !result && !mine;
  return (
    <div className={styles.game1} style={{ ['--hot' as string]: hot }}>
      <div className={styles.stage}>
        <div className={styles.pic}><FeedScene scene={quiz.scene} live={visible} flip /></div>
        <div className={styles.gameTop}>
          <div className={styles.gameHead}>
            <b>{quiz.title}</b>
            <button type="button" className={styles.round} aria-label={t('fd_leave')} onClick={() => nav.pop()}><CloseIcon size={26} /></button>
          </div>
          {step && (
            <>
              <div className={styles.segs} role="img" aria-label={t('share_question_of', { i: step.index + 1, n: total })}>
                {Array.from({ length: total }, (_, i) => {
                  const done: boolean | undefined = log[i];
                  return <i key={i} className={i === step.index && done === undefined ? styles.n : done === undefined ? undefined : done ? styles.r : styles.w} />;
                })}
              </div>
              <div className={styles.clock} aria-hidden="true">{live && m.deadline && <i key={live.question.id} style={{ animationDuration: `${m.play.seconds}s` }} />}</div>
            </>
          )}
        </div>
        {step && (
          <div className={styles.card} style={{ ['--hot' as string]: hot }}>
            {marked && marked.option === answerOf(step.question.id) && <Burst hot={hot} />}
            <div className={`${styles.body} ${styles.solo}`}>
              <div className={styles.words}>
                <h2 className={`${styles.question} ${step.question.body.length > 90 ? styles.long : ''}`}>{step.question.body}</h2>
                <div className={styles.answers} key={step.question.id}>
                  {step.question.options.map((o) => {
                    const good = marked && o.id === answerOf(step.question.id), bad = marked?.option === o.id && !good;
                    return (
                      <button key={o.id} type="button" disabled={Boolean(marked) || m.busy} className={good ? styles.right : bad ? styles.wrong : marked ? styles.dim : undefined} onClick={() => choose(o.id)}>
                        <span>{o.body}</span>
                        {good && <CheckIcon size={22} label={t('fd_is_right')} />}
                        {bad && <CloseIcon size={22} label={t('fd_is_wrong')} />}
                      </button>
                    );
                  })}
                </div>
              </div>
            </div>
          </div>
        )}
        {nothing && (m.error || m.quiz.error
          ? <div className={styles.end}><h2>{t(m.error ?? 'fd_failed')}</h2><div><button type="button" className={actions.primary} onClick={() => { began.current = false; m.clearError(); m.refresh(); }}>{t('try_again')}</button></div></div>
          : <div className={styles.wait} role="status" aria-label={t('loading')}><i /><i /><i /></div>)}
        {(result || (mine && !step)) && (
          <div className={`${styles.card} ${styles.cardResult}`}>
            {result && result.correct === result.total && <Burst hot={hot} />}
            <div className={styles.result}>
              {result ? (
                <>
                  <p className={styles.score}>{result.correct}/{result.total}</p>
                  <h2>{t(result.correct === result.total ? 'fd_perfect' : result.correct ? 'fd_good' : 'fd_tough')}</h2>
                  {result.players > 1 && result.rank > 0 && <p>{t('fd_rank', { rank: String(result.rank), n: String(result.players) })}</p>}
                  <button type="button" className={actions.primary} onClick={() => void send(t('fd_dare_words', { n: String(result.correct), total: String(result.total), title: quiz.title }))}>{t('fd_dare')}</button>
                </>
              ) : (
                <>
                  <h2>{t('fd_yours')}</h2>
                  <p>{t('fd_yours_body')}</p>
                  <button type="button" className={actions.primary} onClick={() => void send(t('fd_share_words', { title: quiz.title }))}>{t('fd_share')}</button>
                  {quiz.checked ? <p>{t('fd_checked')}</p> : quiz.asked ? <p>{t(quiz.asked === 'no' ? 'fd_ask_no' : 'fd_ask_waiting')}</p>
                    : <button type="button" className={styles.quiet} disabled={asking} onClick={() => void ask()}><ShieldIcon size={20} />{t('fd_ask')}</button>}
                </>
              )}
              <button type="button" className={styles.quiet} onClick={() => nav.pop()}>{t('fd_back')}</button>
              <ul className={styles.key} aria-label={t('fd_answers')}>
                {answers.map((a) => <li key={a.id}><span>{a.body}</span><b><CheckIcon size={18} />{a.words}</b>{a.note && <span>{a.note}</span>}</li>)}
              </ul>
            </div>
          </div>
        )}
      </div>
    </div>
  );
}
