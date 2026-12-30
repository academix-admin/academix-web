'use client';

import { useEffect, useRef, useState } from 'react';
import { useIsActiveStack, useIsTop, useNav, useNavTitle } from '@academix-admin/navigation-stack';
import { useToast } from '@academix-admin/toast';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { useSharePlayModel } from '@/app/(public)/play/[code]/useSharePlayModel';
import FeedScene, { hotOf } from '@/components/FeedScene/FeedScene';
import { Between } from '@/components/PlayStage/Moment';
import { CheckIcon, CloseIcon, ShieldIcon } from '@/components/Icons/Icons';
import actions from '@/styles/actions.module.css';
import { feedService } from '@/lib/feed/feed-service';
import { feedSound } from '@/lib/feed/feed-sound';
import { sendQuiz } from '@/lib/feed/feed-share';
import { roundWords } from '@/lib/feed/feed-rules';
import { useShareAddress } from '@/lib/share/share-address';
import type { Score } from '@/lib/share/score';
import type { FeedAnswer, FeedQuiz } from '@/lib/feed/feed-rules';
import { useFeedQuiz } from '@/lib/stacks/feed-stack';
import Burst from '../quiz-feed/burst';
import { Reveal, RoundBar, RoundCard, useQuizRound } from './quiz-round';
import styles from '../quiz-feed/quiz-feed.module.css';
import { quizPlayed } from '@/lib/stacks/effects';

/** A whole quiz from the feed. Its clock, marks and place on the board are the shared quiz's own (share_start, share_answer). */
export default function FeedPlay({ quizId }: { quizId: string }) {
  const { t, lang } = useLanguage();
  const nav = useNav();
  const { opened, reload } = useFeedQuiz(quizId, lang);
  useNavTitle(opened.data?.quiz.title ?? t('page_title_quiz'));
  if (opened.state === 'loading') return <div className={styles.game1}><div className={styles.stage}><div className={styles.wait} role="status" aria-label={t('loading')}><i /><i /><i /></div></div></div>;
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
    setAsking(true); const a = await feedService.ask(quiz.id); setAsking(false);
    if (a.ok) onAsked(); else toast.show({ id: 'fd-ask', tone: 'error', message: t(a.error === 'Feed.ask_later' ? 'fd_ask_later' : 'fd_not_saved') });
  };
  const onTop = useIsTop(), onStack = useIsActiveStack();
  const visible = onTop && onStack;
  const hot = hotOf(quiz.scene);
  const began = useRef(false);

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

  useShareAddress(visible ? `/play/${quiz.code}` : null, { username: userData?.usersUsername });
  const r = useQuizRound({ m, answers, visible, style: quiz.style });
  const [told, setTold] = useState(false);
  const step = r.step;
  const send = async (words: string, score?: Score) => {
    const sent = await sendQuiz({ code: quiz.code, words, username: userData?.usersUsername, score });
    if (sent === 'copied') toast.show({ id: 'fd-copied', tone: 'success', message: t('share_copied') });
    if (sent) void feedService.mark(quiz.id, 'share');
  };

  const total = answers.length;
  const result = !r.marked && m.play.phase === 'result' ? m.play.result : null;
  const nothing = !step && !result && !mine;
  const finished = Boolean(result), telling = finished && !told && quiz.style === 'blind' && Object.keys(r.chosen).length > 0;
  useEffect(() => { if (finished) quizPlayed(quiz.id); }, [finished, quiz.id]);
  return (
    <div className={styles.game1} style={{ ['--hot' as string]: hot }}>
      <div className={styles.stage}>
        <div className={styles.pic}><FeedScene scene={quiz.scene} live={visible} flip /></div>
        <div className={styles.gameTop}>
          <div className={styles.gameHead}>
            <b>{quiz.title}</b>
            <button type="button" className={styles.round} aria-label={t('fd_leave')} onClick={() => nav.pop()}><CloseIcon size={26} /></button>
          </div>
          <RoundBar m={m} r={r} total={total} />
        </div>
        <RoundCard m={m} r={r} hot={hot} />
        {nothing && (m.error || m.quiz.error
          ? <div className={styles.end}><h2>{t(m.error ?? 'fd_failed')}</h2><div><button type="button" className={actions.primary} onClick={() => { began.current = false; m.clearError(); m.refresh(); }}>{t('try_again')}</button></div></div>
          : <Between n={total + 1} total={total} />)}
        {(result || (mine && !step)) && (
          <div className={`${styles.card} ${styles.cardResult}`}>
            {result && !telling && result.correct === result.total && <Burst hot={hot} />}
            {telling ? <Reveal code={quiz.code} answers={answers} chosen={r.chosen} onDone={() => setTold(true)} /> : <div className={styles.result}>
              {result ? (
                <>
                  <p className={styles.score}>{result.correct}/{result.total}</p>
                  <h2>{t(roundWords(result.correct, result.total, 'fd_tough'))}</h2>
                  {result.players > 1 && result.rank > 0 && <p>{t('fd_rank', { rank: String(result.rank), n: String(result.players) })}</p>}
                  <button type="button" className={actions.primary} onClick={() => void send(t('fd_dare_words', { n: String(result.correct), total: String(result.total), title: quiz.title }), { n: result.correct, total: result.total })}>{t('fd_dare')}</button>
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
            </div>}
          </div>
        )}
      </div>
    </div>
  );
}
