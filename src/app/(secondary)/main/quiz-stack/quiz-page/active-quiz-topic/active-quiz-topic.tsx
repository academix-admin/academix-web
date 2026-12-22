'use client';

import { useEffect, useState, useCallback, useRef } from 'react';
import Image from 'next/image';
import styles from './active-quiz-topic.module.css';
import { useLanguage } from '@/context/LanguageContext';
import { ensureSession } from '@/utils/checkers';
import { useUserData } from '@/lib/stacks/user-stack';
import { supabaseBrowser } from '@/lib/supabase/client';
import { UserDisplayQuizTopicModel, QuizPool } from '@/models/user-display-quiz-topic-model';
import { ComponentStateProps } from '@/hooks/use-component-state';
import { useIsTop, useNav, usePageLifecycle } from '@academix-admin/navigation-stack';
import { useActiveQuiz } from '@/lib/stacks/active-quiz-stack';
import { poolsSubscriptionManager, PoolChangeEvent } from '@/lib/managers/PoolsQuizTopicSubscriptionManager';
import { useBottomController, BottomViewer } from '@academix-admin/bottom-viewer';
import { useTimelapseManager, TimelapseType } from '@/lib/managers/TimelapseManager';
import DialogCancel from '@/components/DialogCancel';
import { useTransactionModel } from '@/lib/stacks/transactions-stack';
import { useAwaitableRouter } from '@/hooks/useAwaitableRouter';
import QuizStarter from '../quiz-starter/quiz-starter';
import QuizShareSheet from '../quiz-share-sheet/quiz-share-sheet';
import { poolStatusWords, gameFacts, reached } from '../pool-status';
import { useQuizDisplay } from '@/lib/stacks/quiz-display-stack';
import { useDialog } from '@academix-admin/dialog-viewer';
import { refreshSessionIfNeeded } from '@/utils/sessionRefresh';
import { useTopViewer } from '@/lib/TopViewer';
import { copyToClipboard } from '@/utils/clipboard';
import { dialogLayout } from '@/styles/dialog-layout';

interface LeaveQuizResponse {
  status: string;
  pools_id?: string;
}

const LEAVE_URL = 'https://elfoxu5sxf.execute-api.eu-north-1.amazonaws.com/prod/leave';

/** A pool that has closed, ended or been cancelled is no longer "your quiz". */
function poolIsOver(pool?: QuizPool | null): boolean {
  if (!pool) return false;
  return pool.poolsStatus === 'Pools.closed' || pool.poolsJob === 'PoolJob.cancelled' || pool.poolsJob === 'PoolJob.pool_ended';
}

/**
 * The quiz you are in (5.4c), at the top of the Quiz tab. Kept current without polling: Realtime on
 * the pool while connected, and a re-read when the page comes back into view (navigation-stack
 * `onResume`, which also covers the browser tab returning) and when Realtime reconnects. The old
 * version re-fetched every 10 seconds; it is in _unused/academix-web/active-quiz-v1.
 */
export default function ActiveQuizTopic({ onStateChange }: ComponentStateProps) {
  const { t, lang } = useLanguage();
  const nav = useNav();
  const pageOnTop = useIsTop();
  const { userData, __meta } = useUserData();
  const [activeQuiz, demandActiveQuiz, setActiveQuiz, { isHydrated }] = useActiveQuiz(lang);
  const [transactionModels, , setTransactionModels] = useTransactionModel(lang);
  const { closeDisplay } = useQuizDisplay();
  const { showToast, ToastComponent } = useTopViewer();
  const activeRef = useRef(activeQuiz);
  activeRef.current = activeQuiz;
  const refreshingRef = useRef(false);

  useEffect(() => {
    if (!isHydrated || !activeQuiz) return;
    nav.provideObject('getActiveQuiz', () => activeQuiz, { global: true, scope: 'quiz-topics' });
  }, [isHydrated, activeQuiz, nav]);

  const handlePoolChange = useCallback((event: PoolChangeEvent) => {
    const { eventType, newRecord: quizPool, oldRecordId: poolsId } = event;
    if (activeQuiz?.quizPool?.poolsId !== quizPool?.poolsId && activeQuiz?.quizPool?.poolsId !== poolsId) return;
    if (eventType === 'DELETE' && poolsId) {
      setActiveQuiz(null);
    } else if (quizPool) {
      if (poolIsOver(quizPool)) {
        // _quiz_02: a cancelled pool is kept (not deleted), so say why your quiz went and that the
        // entry is back. Enough players means the start itself failed.
        // The waiting screen, when it is open over this page, says it in its own sheet; say it once.
        if (quizPool.poolsJob === 'PoolJob.cancelled' && pageOnTop) {
          const min = activeQuiz?.quizPool?.challengeModel?.challengeMinParticipant ?? 2;
          const filled = (activeQuiz?.quizPool?.poolsMembersCount ?? 0) >= min;
          showToast(t(filled ? 'aq_cancel_failed' : 'aq_cancel_short'), 'error', 6000);
        }
        setActiveQuiz(null);
        poolsSubscriptionManager.removeQuizTopicPool(quizPool.poolsId);
        return;
      }
      const topicModel = UserDisplayQuizTopicModel.from(activeQuiz);
      setActiveQuiz(topicModel.copyWith({ quizPool: topicModel?.quizPool?.getStreamedUpdate(quizPool) }));
    }
  }, [activeQuiz, setActiveQuiz, showToast, t, pageOnTop]);

  useEffect(() => {
    poolsSubscriptionManager.attachListener(handlePoolChange);
    return () => poolsSubscriptionManager.removeListener(handlePoolChange);
  }, [handlePoolChange]);

  useEffect(() => {
    if (!activeQuiz) {
      closeDisplay();
      return;
    }
    const poolsId = activeQuiz.quizPool?.poolsId;
    if (poolsId) poolsSubscriptionManager.addQuizTopicPool({ poolsId, poolsSubscriptionType: 'active' });
  }, [activeQuiz]);

  const fetchActiveQuiz = useCallback(async (): Promise<UserDisplayQuizTopicModel | null> => {
    try {
      const { data, error } = await supabaseBrowser.rpc('get_active_quiz', { p_locale: lang });
      if (error) {
        console.error('[ActiveQuizTopic] get_active_quiz:', error);
        return null;
      }
      return data ? new UserDisplayQuizTopicModel(data) : null;
    } catch (err) {
      console.error('[ActiveQuizTopic] get_active_quiz:', err);
      onStateChange?.('error');
      return null;
    }
  }, [lang]);

  useEffect(() => {
    if (!userData) return;
    demandActiveQuiz(async ({ set }) => {
      const active = await fetchActiveQuiz();
      set(active);
      // 'data' only when there really is an active quiz, so the page's empty/error view can show.
      onStateChange?.(active ? 'data' : 'none');
    });
  }, [demandActiveQuiz, userData]);

  /** Re-read the active quiz and apply it only if it changed. */
  const refresh = useCallback(async () => {
    if (!userData || refreshingRef.current) return;
    refreshingRef.current = true;
    try {
      const active = await fetchActiveQuiz();
      const prev = activeRef.current;
      if (JSON.stringify(active?.quizPool ?? null) === JSON.stringify(prev?.quizPool ?? null)) return;
      if (active?.quizPool) {
        poolsSubscriptionManager.handleQuizTopicData('UPDATE', active.quizPool, undefined, active.quizPool.poolsId);
      }
      if (!active && prev?.quizPool?.poolsId) {
        poolsSubscriptionManager.handleQuizTopicData('DELETE', null, prev.quizPool.poolsId, prev.quizPool.poolsId);
        poolsSubscriptionManager.removeQuizTopicPool(prev.quizPool.poolsId);
      }
      setActiveQuiz(active);
    } finally {
      refreshingRef.current = false;
    }
  }, [userData, fetchActiveQuiz, setActiveQuiz]);

  useEffect(() => {
    if (__meta.isHydrated) void refresh();
  }, [__meta.isHydrated]);
  usePageLifecycle(nav, { onResume: () => { void refresh(); } }, [refresh]);
  useEffect(() => poolsSubscriptionManager.onReconnect(() => { void refresh(); }), [refresh]);

  const dropActive = (poolsId?: string | null) => {
    if (activeQuiz?.quizPool?.poolsId) poolsSubscriptionManager.removeQuizTopicPool(activeQuiz.quizPool.poolsId);
    setActiveQuiz(null);
    const gone = poolsId || activeQuiz?.quizPool?.poolsId;
    setTransactionModels(transactionModels.filter((m) => m.poolsId !== gone));
  };

  const handleLeave = async () => {
    try {
      const jwt = await ensureSession();
      if (!jwt) {
        showToast(t('aq_leave_failed'), 'error');
        return;
      }
      // No user id: the Lambda reads the caller from the JWT.
      const response = await fetch(LEAVE_URL, {
        method: 'POST',
        headers: { Authorization: `Bearer ${jwt}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({ locale: lang }),
      });
      const leave: LeaveQuizResponse = await response.json();
      if (leave.status === 'PoolActive.success' || leave.status === 'PoolActive.no_active') {
        dropActive(leave.pools_id);
        showToast(t('aq_left'), 'success');
      } else if (leave.status === 'PoolActive.blocked') {
        showToast(t('aq_leave_blocked'), 'error');
        void refresh();
      } else {
        showToast(t('aq_leave_failed'), 'error');
      }
    } catch (error) {
      console.error('[ActiveQuizTopic] leave:', error);
      showToast(t('aq_leave_failed'), 'error');
    }
  };

  return (
    <>
      <ToastComponent />
      {activeQuiz && (
        <div className={styles.container}>
          <CurrentQuizCard
            topic={activeQuiz}
            onOpen={() => nav.push('quiz_commitment', { poolsId: activeQuiz.quizPool?.poolsId, action: 'active' })}
            onLeave={handleLeave}
            onCopied={(ok) => showToast(ok ? t('code_copied') : t('copy_failed'), ok ? 'success' : 'error')}
          />
        </div>
      )}
    </>
  );
}

interface CurrentQuizCardProps {
  topic: UserDisplayQuizTopicModel;
  onOpen: () => void;
  onLeave: () => Promise<void>;
  onCopied: (ok: boolean) => void;
}

/**
 * Your quiz as a card, in the open quiz card's language: the topic and the game, its state live,
 * how full, how far you have answered once it has started, then the code (share sheet) and Leave
 * (before it starts, with a confirm) or Continue (once you can play). The top opens the quiz's page.
 */
function CurrentQuizCard({ topic, onOpen, onLeave, onCopied }: CurrentQuizCardProps) {
  const { t } = useLanguage();
  const nav = useNav();
  const { userData } = useUserData();
  const { replaceAndWait } = useAwaitableRouter();
  const timelapseManager = useTimelapseManager();
  const { controlDisplayMessage, lastEvent, closeDisplay } = useQuizDisplay();
  const [codeId, codeController, codeIsOpen] = useBottomController();
  const [starterId, starterController, starterIsOpen] = useBottomController();
  const leaveDialog = useDialog();
  const [remaining, setRemaining] = useState(0);
  const [imageError, setImageError] = useState(false);
  const [leaving, setLeaving] = useState(false);
  const [opening, setOpening] = useState(false);

  const pool = topic.quizPool;
  const challenge = pool?.challengeModel;
  const code = pool?.poolsCode || '';
  const job = pool?.poolsJob || '';
  const open = pool?.poolsStatus === 'Pools.open';
  const answered = pool?.questionTrackerCount || 0;
  const total = challenge?.challengeQuestionCount || 0;

  const handleTimeUpdate = (ms: number) => setRemaining(Math.floor(ms / 1000));

  useEffect(() => {
    if (!timelapseManager.current || !pool?.poolsJobEndAt) return;
    const endTime = new Date(pool.poolsJobEndAt);
    const startTime = new Date();
    if (isNaN(endTime.getTime()) || startTime >= endTime) {
      setRemaining(0);
      return;
    }
    if (pool.poolsJob) controlDisplayMessage(pool.poolsJob, pool.poolsJobEndAt);
    try {
      if (timelapseManager.current.isTimerInitialized) timelapseManager.current.reset();
      timelapseManager.current.setupLapse(startTime, endTime, TimelapseType.second);
      timelapseManager.current.addListener(handleTimeUpdate);
      timelapseManager.current.start();
      return () => { timelapseManager.current?.removeListener(handleTimeUpdate); };
    } catch (error) {
      console.error('Quiz timer error:', error);
    }
  }, [pool?.poolsJobEndAt, pool?.poolsJob]);

  usePageLifecycle(nav, {
    onResume: () => { if (pool?.poolsJob && pool?.poolsJobEndAt) controlDisplayMessage(pool.poolsJob, pool.poolsJobEndAt); },
    onPause: () => { if (pool?.poolsJob && pool?.poolsJobEndAt) controlDisplayMessage(pool.poolsJob, pool.poolsJobEndAt); },
  }, [topic]);

  // The starter sheet opens as the quiz is about to start (quiz-display-stack decides when).
  useEffect(() => {
    starterController.close();
    if (lastEvent?.isOpen) starterController.open();
  }, [lastEvent]);

  // You can play from the moment it starts until its play time runs out (re-checked every tick).
  const canPlay = (() => {
    if (!pool || pool.poolsStatus !== 'Pools.active' || !pool.poolsJobEndAt) return false;
    if (pool.poolsJob === 'PoolJob.pool_period') return !reached(pool.poolsJobEndAt);
    if (pool.poolsJob === 'PoolJob.start_pool') return reached(pool.poolsJobEndAt);
    return false;
  })();

  const closeStarter = () => {
    starterController.close();
    closeDisplay();
  };

  const play = async () => {
    if (!userData || !pool?.poolsId) return;
    setOpening(true);
    try {
      await refreshSessionIfNeeded();
      await nav.popToRoot();
      closeStarter();
      await replaceAndWait(`/quiz/${pool.poolsId}`);
    } finally {
      setOpening(false);
    }
  };

  const copyCode = async () => {
    try {
      await copyToClipboard(code);
      onCopied(true);
      codeController.close();
    } catch {
      onCopied(false);
    }
  };

  const confirmLeave = async () => {
    setLeaving(true);
    try {
      await onLeave();
    } finally {
      setLeaving(false);
      leaveDialog.close();
    }
  };

  const status = poolStatusWords(t, job, remaining);
  const joined = challenge && challenge.challengeMaxParticipant > 0
    ? t('qz_joined', { n: String(pool?.poolsMembersCount ?? 0), max: String(challenge.challengeMaxParticipant) })
    : null;
  const initials = topic.topicsIdentity.split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0].toUpperCase()).join('');

  return (
    <div className={styles.card}>
      <button type="button" className={styles.main} onClick={onOpen}>
        <span className={styles.yours}>{t('aq_yours')}</span>
        <span className={styles.head}>
          <span className={styles.tile} aria-hidden="true">
            {topic.topicsImageUrl && !imageError ? (
              <Image src={topic.topicsImageUrl} alt="" width={52} height={52} className={styles.tileImg} onError={() => setImageError(true)} />
            ) : initials}
          </span>
          <span className={styles.words}>
            <span className={styles.title}>{topic.topicsIdentity}</span>
            <span className={styles.facts}>{gameFacts(t, challenge)}</span>
          </span>
          <svg className={styles.chevron} width="20" height="20" viewBox="0 0 24 24" aria-hidden="true">
            <path d="M9 6l6 6-6 6" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
        </span>
        <span className={styles.status}>
          <span className={styles.chip} aria-live="polite"><i aria-hidden="true" />{status}</span>
          {joined && <span className={styles.joined}>{joined}</span>}
        </span>
        {!open && total > 0 && (
          <span className={styles.progress}>
            <span className={styles.bar} aria-hidden="true"><i style={{ width: `${Math.min(100, (answered / total) * 100)}%` }} /></span>
            <span className={styles.progressText}>{t('aq_answered', { n: String(answered), total: String(total) })}</span>
          </span>
        )}
      </button>
      <div className={styles.actions}>
        {code && (
          <button type="button" className={styles.code} onClick={() => codeController.open()} aria-label={t('oq_share_code')}>{code}</button>
        )}
        {open ? (
          <button type="button" className={styles.leave} onClick={() => leaveDialog.open()} disabled={leaving}>{t('aq_leave')}</button>
        ) : (
          <button type="button" className={styles.play} onClick={play} disabled={!canPlay || opening}>
            {opening ? <span className={styles.spinner} aria-label={t('loading')} /> : t('continue')}
          </button>
        )}
      </div>

      <leaveDialog.DialogViewer
        historyRoute="active-quiz-leave"
        title={t('aq_leave_title')}
        message={t('aq_leave_body')}
        buttons={[
          { text: t('aq_stay'), variant: 'secondary', disabled: leaving, onClick: () => leaveDialog.close() },
          { text: t('aq_leave'), variant: 'danger', loading: leaving, onClick: confirmLeave },
        ]}
        showCancel={false}
        closeOnBackdrop={!leaving}
        layoutProp={{ ...dialogLayout, margin: '16px', maxWidth: '420px', borderRadius: '16px' }}
      />

      <QuizShareSheet historyRoute="active-quiz-code" id={codeId} isOpen={codeIsOpen} onClose={codeController.close} code={code} onCopy={copyCode} />

      <BottomViewer
        historyRoute="active-quiz-start"
        id={starterId}
        isOpen={starterIsOpen}
        onClose={closeStarter}
        cancelButton={{ position: 'right', onClick: closeStarter, view: <DialogCancel /> }}
        layoutProp={{ backgroundColor: 'var(--bg)', handleColor: 'var(--line)', handleWidth: '48px' }}
        closeThreshold={0.2}
        zIndex={1000}
      >
        {lastEvent?.status && lastEvent?.jobEndAt && (
          <QuizStarter
            title={topic.topicsIdentity}
            facts={gameFacts(t, challenge)}
            status={lastEvent.status}
            jobEndAt={lastEvent.jobEndAt}
            isLoading={opening}
            onContinueClick={play}
          />
        )}
      </BottomViewer>
    </div>
  );
}
