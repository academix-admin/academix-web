'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { useRouter } from 'next/navigation';
import { Scaffold, useNav, useObject, usePageLifecycle } from '@academix-admin/navigation-stack';
import { useDemandState } from '@academix-admin/state-stack';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { BottomViewer } from '@academix-admin/bottom-viewer';
import { useDialog } from '@academix-admin/dialog-viewer';
import { Header } from '@academix-admin/header';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import { useAwaitableRouter } from '@/hooks/useAwaitableRouter';
import { useUserData } from '@/lib/stacks/user-stack';
import { useActiveQuiz } from '@/lib/stacks/active-quiz-stack';
import { useOpenGame } from '@/lib/stacks/open-game-stack';
import { useTransactionModel } from '@/lib/stacks/transactions-stack';
import { useQuizDisplay } from '@/lib/stacks/quiz-display-stack';
import { poolsSubscriptionManager, type PoolChangeEvent } from '@/lib/managers/PoolsQuizTopicSubscriptionManager';
import { leaveGame, readActiveGame, readGame } from '@/lib/play/game-service';
import { supabaseBrowser } from '@/lib/supabase/client';
import { UserDisplayQuizTopicModel } from '@/models/user-display-quiz-topic-model';
import { refreshSessionIfNeeded } from '@/utils/sessionRefresh';
import { dialogLayout } from '@/styles/dialog-layout';
import DialogCancel from '@/components/DialogCancel';
import QuizDetailsViewer from '../../shared/quiz-details-viewer/quiz-details-viewer';
import QuizRuleAcceptance from '../quiz_rule-acceptance/quiz_rule-acceptance';
import QuizPayoutAcceptance from '../quiz_payout-acceptance/quiz_payout-acceptance';
import { countdown, gameFacts, poolStatusWords, reached } from '../quiz-page/pool-status';
import { useSecondsLeft } from '../use-seconds-left';
import { useJoinGame } from '../join/use-join-game';
import JoinSheet from '../join/join-sheet';
import styles from './quiz-commitment.module.css';

interface QuizCommitmentProps {
  poolsId: string;
  /** 'active' = the player is in it; anything else = a game to join. */
  action: string;
}

/** Why there is nothing more to wait for: 'over' = it ended while this device was offline. */
type Ended = 'left' | 'cancelled' | 'closed' | 'deleted' | 'over';

const amount = (n: number) => Number(n).toLocaleString(undefined, { maximumFractionDigits: 2 });

/**
 * One game: joining it, then waiting for it (5.4c; rebuilt 25 Dec, ACADEMIX_PLAN Part X rows 1 and 2).
 * The page reads its own game by id, so it opens from any tab and survives a reload; a list that already
 * has the game hands it over and nothing is read. Joining is the shared useJoinGame. Live without polling:
 * Realtime, then a re-read on coming back and on reconnect; a failed re-read keeps what is shown. The
 * version before is in _unused/academix-web/quiz-commitment-v2.
 */
export default function QuizCommitment({ poolsId, action }: QuizCommitmentProps) {
  const { theme } = useTheme();
  const { t, tNode, lang } = useLanguage();
  const nav = useNav();
  nav.title(t('page_title_quiz_commitment'));
  const isTop = nav.isTop();
  const router = useRouter();
  const { replaceAndWait } = useAwaitableRouter();
  const { userData } = useUserData();
  const [activeQuiz, , setActiveQuiz] = useActiveQuiz(lang);
  const [transactions, , setTransactions] = useTransactionModel(lang);
  const { controlDisplayMessage, closeDisplay } = useQuizDisplay();

  const { game, load, retry, seed } = useOpenGame(poolsId, lang);
  const quiz = game.quiz;
  const quizRef = useRef(quiz);
  quizRef.current = quiz;
  const mine = action === 'active' || activeQuiz?.quizPool?.poolsId === poolsId;

  const [ended, setEnded] = useState<Ended | null>(null);
  const [notice, setNotice] = useState('');
  const [leaving, setLeaving] = useState(false);
  const [opening, setOpening] = useState(false);
  const autoStarted = useRef(false);
  const leaveDialog = useDialog();

  // The game: from the list or code that opened this page, else the one the player is in, else read by id.
  const byId = useObject<(id: string) => UserDisplayQuizTopicModel | undefined>('getQuizByPoolsId', { global: true, scope: 'quiz-topics' });
  const byCode = useObject<UserDisplayQuizTopicModel | null>('getCodeQuiz', { global: true, scope: 'quiz-topics' });
  useEffect(() => {
    if (!userData || quizRef.current) return;
    const isThis = (q: UserDisplayQuizTopicModel | null | undefined) => (q?.quizPool?.poolsId === poolsId ? q : null);
    const handed = isThis(activeQuiz)
      ?? isThis(byId.isProvided ? byId.getter()?.(poolsId) : null)
      ?? isThis(byCode.isProvided ? byCode.getter() : null);
    if (handed) seed(handed);
    else load(mine);
    // eslint-disable-next-line react-hooks/exhaustive-deps -- the getters are read when they are provided
  }, [userData, poolsId, activeQuiz, byId.isProvided, byCode.isProvided, mine, load, seed]);

  const end = useCallback((why: Ended) => {
    setEnded((was) => was ?? why);
    closeDisplay();
    // eslint-disable-next-line react-hooks/exhaustive-deps -- closeDisplay only writes an atom
  }, []);

  const onPoolChange = useCallback((event: PoolChangeEvent) => {
    const shown = quizRef.current;
    const pool = event.newRecord;
    if (!shown || (pool?.poolsId !== poolsId && event.oldRecordId !== poolsId)) return;
    if (event.eventType === 'DELETE') { end('deleted'); return; }
    if (!pool) return;
    const model = UserDisplayQuizTopicModel.from(shown);
    seed(model.copyWith({ quizPool: model.quizPool?.getStreamedUpdate(pool) }));
    // _quiz_02: a game that cannot run is cancelled (kept, not deleted), and the entry comes back.
    if (pool.poolsJob === 'PoolJob.cancelled') end('cancelled');
    else if (pool.poolsJob === 'PoolJob.pool_ended') end('closed');
  }, [poolsId, seed, end]);

  useEffect(() => {
    poolsSubscriptionManager.attachListener(onPoolChange, false);
    return () => poolsSubscriptionManager.removeListener(onPoolChange);
  }, [onPoolChange]);

  // Follow this game even when no list on screen does (opened from Home, a link or a reload).
  const loaded = quiz !== null;
  useEffect(() => {
    if (!loaded || poolsSubscriptionManager.hasPoolSubscription(poolsId)) return;
    poolsSubscriptionManager.addQuizTopicPool({ poolsId, poolsSubscriptionType: 'public' });
    return () => {
      // Joining marks it 'active': then the Quiz tab's card owns it.
      if (poolsSubscriptionManager.getPoolSubscriptionType(poolsId) === 'public') poolsSubscriptionManager.removeQuizTopicPool(poolsId);
    };
  }, [loaded, poolsId]);

  const refresh = useCallback(async () => {
    if (!quizRef.current || ended) return;
    const read = mine ? await readActiveGame(lang) : await readGame(poolsId, lang);
    if (!read.ok) return;
    if (read.value?.pools_details?.pools_id === poolsId) seed(new UserDisplayQuizTopicModel(read.value));
    else if (mine) end('over');
  }, [ended, mine, lang, poolsId, seed, end]);
  useEffect(() => poolsSubscriptionManager.onReconnect(() => { void refresh(); }), [refresh]);

  const pool = quiz?.quizPool;
  const job = pool?.poolsJob ?? '';
  const jobEndsAt = pool?.poolsJobEndAt;
  usePageLifecycle(nav, {
    onResume: () => {
      if (mine && job && jobEndsAt) controlDisplayMessage(job, jobEndsAt);
      void refresh();
    },
  }, [mine, job, jobEndsAt, refresh]);

  const challenge = pool?.challengeModel ?? null;
  const join = useJoinGame(quiz && challenge ? { topicsId: quiz.topicsId, topic: quiz.topicsIdentity, challenge, poolsId } : null, {
    joined: async (joined) => {
      seed(joined);
      await nav.replaceParam({ poolsId: joined.quizPool?.poolsId ?? poolsId, action: 'active' });
    },
    gone: () => end('deleted'),
  });

  const confirmLeave = async () => {
    setLeaving(true);
    setNotice('');
    const outcome = await leaveGame(lang);
    setLeaving(false);
    leaveDialog.close();
    if (outcome.kind === 'left') {
      poolsSubscriptionManager.removeQuizTopicPool(poolsId);
      setTransactions(transactions.filter((m) => m.poolsId !== (outcome.poolsId ?? poolsId)));
      end('left');
      setActiveQuiz(null);
    } else if (outcome.kind !== 'signedOut') {
      setNotice(t(outcome.kind === 'started' ? 'aq_leave_blocked' : 'aq_leave_failed'));
      if (outcome.kind === 'started') void refresh();
    }
  };

  const play = async () => {
    if (!userData || opening) return;
    setOpening(true);
    try {
      await refreshSessionIfNeeded();
      await nav.popToRoot();
      await replaceAndWait(`/quiz/${poolsId}`);
    } finally {
      setOpening(false);
    }
  };

  const exit = () => { void nav.popToRoot(); };

  // 5.4d step 6: nobody else came, so offer a free practice round on the same topic, only when one can
  // start (practice_available, _quiz_08). Shown when the check cannot be read: that page explains itself.
  const practiceKey = `practice-available:${quiz?.topicsId ?? ''}`;
  const [practice, demandPractice] = useDemandState<string | null>(null, { key: practiceKey, scope: 'secondary_flow', deps: [practiceKey, lang] });
  useEffect(() => {
    if (ended !== 'cancelled' || !quiz?.topicsId) return;
    demandPractice(async ({ set }) => {
      const { data, error } = await supabaseBrowser.rpc('practice_available', { p_locale: lang, p_topic_id: quiz.topicsId });
      set(error ? 'unknown' : String(data?.status ?? 'unknown'));
    });
  }, [ended, quiz?.topicsId, lang, demandPractice]);

  // popToRoot rewinds browser history (history.go), which lands as a popstate after the promise resolves;
  // a push made before that lands is undone by it. So push once the rewind has landed.
  const practiseInstead = async () => {
    const topic = quiz?.topicsId;
    const landed = new Promise<void>((resolve) => {
      const done = () => { window.removeEventListener('popstate', done); resolve(); };
      window.addEventListener('popstate', done);
      window.setTimeout(done, 800);
    });
    await nav.popToRoot();
    await landed;
    if (topic) router.push(`/practice/${topic}`);
  };

  const secondsLeft = useSecondsLeft(jobEndsAt);
  const joinedNow = pool?.poolsMembersCount ?? 0;
  const maxSeats = challenge?.challengeMaxParticipant ?? 0;
  const minSeats = challenge?.challengeMinParticipant ?? 0;
  const seats = Math.min(maxSeats, 12);
  const canPlay = mine && pool?.poolsStatus === 'Pools.active' && !!jobEndsAt
    && ((job === 'PoolJob.pool_period' && !reached(jobEndsAt)) || (job === 'PoolJob.start_pool' && reached(jobEndsAt)));
  const prize = challenge && challenge.challengeTopShare > 0
    ? challenge.gameModeModel?.gameModeChecker === 'GameMode.1v1'
      ? t('qc_prize_1v1', { top: amount(challenge.challengeTopShare), second: amount(challenge.challengeMidShare) })
      : t('qc_prize_group', { top: amount(challenge.challengeTopShare), mid: amount(challenge.challengeMidShare), bot: amount(challenge.challengeBotShare) })
    : '';
  // What happens next, in words (5.4c): the player always knows what they are waiting for.
  const next = (() => {
    if (job === 'PoolJob.waiting' || job === 'PoolJob.extended_waiting') {
      return maxSeats > 0 && joinedNow >= maxSeats ? t('qw_next_full') : t('qw_next_waiting', { min: String(minSeats) });
    }
    if (job === 'PoolJob.start_pool') return canPlay ? t('qw_next_now') : t('qw_next_starting');
    if (job === 'PoolJob.pool_period') return t('qw_next_playing');
    return '';
  })();
  // The panel's label says what the clock counts to; the clock itself carries the time.
  const panelLabel = (() => {
    if (job === 'PoolJob.start_pool') return canPlay ? t('qs_started') : t('qs_starts_in');
    if (job === 'PoolJob.pool_period') return t('qs_time_left');
    if (job === 'PoolJob.cancelled') return t('oq_cancelled');
    if (job === 'PoolJob.waiting' || job === 'PoolJob.extended_waiting') return t('qs_waiting');
    return poolStatusWords(t, job, secondsLeft);
  })();

  // 5.4d (owner): play starts by itself. On this page, the moment play opens, the questions open.
  useEffect(() => {
    if (!canPlay || ended || autoStarted.current || !isTop) return;
    autoStarted.current = true;
    void play();
    // eslint-disable-next-line react-hooks/exhaustive-deps -- once, when play opens
  }, [canPlay, ended, isTop]);

  const price = challenge?.challengePrice ?? 0;
  const nobody = ended === 'cancelled' && !!quiz?.quizPool?.poolsDuration;   // it had started, and nobody picked an answer (_quiz_09)
  const short = !nobody && (minSeats === 0 || joinedNow < minSeats);
  const endedTitle: Record<Ended, string> = {
    left: 'aq_left_title', cancelled: 'qw_cancelled_title', closed: 'qs_closed', deleted: 'qw_gone_title', over: 'qs_closed',
  };
  const offerPractice = ended === 'cancelled' && short && !!quiz?.topicsId && practice !== 'Practice.not_enough';
  const topic = <strong>{quiz?.topicsIdentity ?? ''}</strong>;

  return (
    <Scaffold appBar={<Header title={t(mine ? 'aq_yours' : 'qw_join_title')} theme={theme} onBack={() => nav.pop()} position="static" />}>
      <div className={styles.page}>
        {game.status === 'loading' && (
          <div className={styles.loading} role="status" aria-label={t('loading')}>
            <i className={styles.skeletonHead} /><i className={styles.skeletonPanel} /><i className={styles.skeletonRow} /><i className={styles.skeletonRow} />
          </div>
        )}
        {(game.status === 'error' || game.status === 'gone') && (
          <section className={styles.state} role="alert">
            <h2 className={styles.stateTitle}>{t(game.status === 'gone' ? 'qw_gone_title' : 'qw_failed_title')}</h2>
            <p className={styles.stateBody}>{t(game.status === 'gone' ? 'qw_gone_body' : 'qc_load_failed')}</p>
            {game.status === 'error'
              ? <button type="button" className={styles.primary} onClick={() => retry(mine)}>{t('try_again')}</button>
              : <button type="button" className={styles.primary} onClick={exit}>{t('go_back')}</button>}
          </section>
        )}

        {quiz && pool && (
          <>
            <QuizDetailsViewer topicsModel={quiz} />
            <section className={styles.panel}>
              <span className={styles.panelState} aria-live="polite">{panelLabel}</span>
              {secondsLeft > 0 && <span className={styles.panelClock} role="timer">{countdown(secondsLeft)}</span>}
              {next && <span className={styles.panelNote}>{next}</span>}
              {maxSeats > 0 && (
                <button type="button" className={styles.seats} onClick={() => nav.push('pool_members', { poolsId })}>
                  <span className={styles.seatDots} aria-hidden="true">
                    {Array.from({ length: seats }, (_, i) => (
                      <i key={i} className={i < Math.min(joinedNow, seats) ? styles.seatOn : undefined} />
                    ))}
                  </span>
                  <span className={styles.seatWords}>{t('qz_joined', { n: String(joinedNow), max: String(maxSeats) })}</span>
                  <span className={styles.seatLink}>{t('qw_see_players')}</span>
                </button>
              )}
            </section>

            {challenge && (
              <section className={styles.facts}>
                <span className={styles.factsLine}>{gameFacts(t, challenge)}</span>
                {prize && <span className={styles.prize}>{prize}</span>}
              </section>
            )}

            <div className={styles.rows}>
              <QuizRuleAcceptance />
              <QuizPayoutAcceptance challengeId={challenge?.challengeId || ''} />
            </div>

            {notice && <p className={styles.notice} role="alert">{notice}</p>}

            {mine && pool.poolsStatus === 'Pools.open' && (
              <button type="button" className={styles.quietWide} onClick={() => { setNotice(''); leaveDialog.open(); }} disabled={leaving}>{t('aq_leave')}</button>
            )}
            {mine && pool.poolsStatus !== 'Pools.open' && (
              <>
                <FloatingAction label={t('qs_play')} onClick={() => void play()} disabled={!canPlay} loading={opening} align="center" wide className={styles.fab} />
                <FloatingActionSpacer />
              </>
            )}
            {!mine && challenge && (
              <>
                <FloatingAction label={price > 0 ? t('qc_join', { amount: amount(price) }) : t('qc_join_free')} onClick={join.open} align="center" wide className={styles.fab} />
                <FloatingActionSpacer />
              </>
            )}
          </>
        )}
      </div>

      <JoinSheet join={join} />

      <leaveDialog.DialogViewer
        historyRoute="quiz-commitment-leave"
        title={t('aq_leave_title')}
        message={t('aq_leave_body')}
        buttons={[
          { text: t('aq_stay'), variant: 'secondary', disabled: leaving, onClick: () => leaveDialog.close() },
          { text: t('aq_leave'), variant: 'danger', loading: leaving, onClick: () => { void confirmLeave(); } },
        ]}
        showCancel={false}
        closeOnBackdrop={!leaving}
        layoutProp={{ ...dialogLayout, margin: '16px', maxWidth: '420px', borderRadius: '16px' }}
      />

      <BottomViewer
        id="quiz-commitment-ended"
        isOpen={ended !== null && isTop}
        onClose={exit}
        cancelButton={{ position: 'right', onClick: exit, view: <DialogCancel /> }}
        layoutProp={{ backgroundColor: 'var(--bg)', handleColor: 'var(--line)', handleWidth: '48px', maxWidth: '560px', maxHeight: '88dvh' }}
        closeThreshold={0.2}
        zIndex={1000}
      >
        {ended && (
          <div className={styles.infoSheet}>
            <h3 className={styles.infoTitle}>{t(nobody ? 'aq_nobody_title' : endedTitle[ended])}</h3>
            <p className={styles.infoBody}>
              {ended === 'left' && t('qw_left_body')}
              {ended === 'cancelled' && t(nobody ? 'aq_cancel_nobody' : short ? 'aq_cancel_short' : 'aq_cancel_failed')}
              {ended === 'closed' && tNode('pool_already_ended', { topic })}
              {ended === 'deleted' && t('qw_gone_body')}
              {ended === 'over' && t('qw_over_body')}
            </p>
            {offerPractice && (
              <>
                <p className={styles.infoBody}>{t('qw_practise_instead_body')}</p>
                <button type="button" className={styles.primary} onClick={() => void practiseInstead()}>{t('qw_practise_instead')}</button>
              </>
            )}
            <button type="button" className={offerPractice ? styles.quietWide : styles.primary} onClick={exit}>{t('go_back')}</button>
          </div>
        )}
      </BottomViewer>
    </Scaffold>
  );
}
