'use client';

import { useEffect, useState, useRef, useCallback } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import Image from 'next/image';
import styles from './quiz-commitment.module.css';
import { supabaseBrowser } from '@/lib/supabase/client';
import { Scaffold, useNav, usePageLifecycle, useProvideObject, useObject } from "@academix-admin/navigation-stack";
import { poolStatusWords, gameFacts, reached, countdown } from '../quiz-page/pool-status';
import { useSecondsLeft } from '../use-seconds-left';
import { Header } from '@academix-admin/header';
import { capitalizeWords } from '@/utils/textUtils';
import { ensureSession } from '@/utils/checkers';
import { useUserData } from '@/lib/stacks/user-stack';
import { UserData } from '@/models/user-data';
import { BackendRedeemCodeModel } from '@/models/redeem-code-model';
import { RedeemCodeModel } from '@/models/redeem-code-model';
import LoadingView from '@/components/LoadingView/LoadingView';
import NoResultsView from '@/components/NoResultsView/NoResultsView';
import ErrorView from '@/components/ErrorView/ErrorView';
import DialogCancel from '@/components/DialogCancel';

import { useDemandState } from '@academix-admin/state-stack';
import { PaginateModel } from '@/models/paginate-model';
import { StateStack } from '@academix-admin/state-stack';
import { usePublicQuiz } from "@/lib/stacks/public-quiz-stack";
import { UserDisplayQuizTopicModel } from '@/models/user-display-quiz-topic-model';
import { GameModeModel } from '@/models/user-display-quiz-topic-model';
import { ChallengeModel } from '@/models/user-display-quiz-topic-model';
import QuizRuleAcceptance from "../quiz_rule-acceptance/quiz_rule-acceptance";
import QuizPayoutAcceptance from "../quiz_payout-acceptance/quiz_payout-acceptance";
import QuizDetailsViewer from "../../shared/quiz-details-viewer/quiz-details-viewer";
import { TransactionModel } from '@/models/transaction-model';
import { BackendTransactionModel } from '@/models/transaction-model';
import { useTransactionModel } from '@/lib/stacks/transactions-stack';
import { BottomViewer, useBottomController } from "@academix-admin/bottom-viewer";
import { useUserBalance } from '@/lib/stacks/user-balance-stack';
import { usePlayCredit, entrySplit } from '@/lib/stacks/play-credit-stack';
import { useActiveQuiz } from "@/lib/stacks/active-quiz-stack";
import { poolsSubscriptionManager } from '@/lib/managers/PoolsQuizTopicSubscriptionManager';
import { PoolChangeEvent } from '@/lib/managers/PoolsQuizTopicSubscriptionManager';
import { useRouter } from 'next/navigation';
import { useAwaitableRouter } from "@/hooks/useAwaitableRouter";
import { useQuizDisplay } from "@/lib/stacks/quiz-display-stack";
import { PinData } from '@/models/pin-data';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import { useDialog } from '@academix-admin/dialog-viewer';
import { refreshSessionIfNeeded } from '@/utils/sessionRefresh';
import { dialogLayout } from '@/styles/dialog-layout';

interface LeaveQuizResponse {
  status: string;
  pools_id?: string;
}

interface QuizChallengeProps {
  poolsId: string;
  action: string;
}

interface EngageQuizResponse {
  status: string;
  quiz_pool: any;
  transaction_details?: BackendTransactionModel;
  attempts_left?: number | null;
  locked_until?: string | null;
  not_set?: boolean | null
}


export default function QuizCommitment(props: QuizChallengeProps) {
  const { theme, applyTheme } = useTheme();
  const { t, tNode, lang } = useLanguage();
  const nav = useNav();
  // Names the browser tab, the back/forward entry, and the slug in a path URL.
  nav.title(t('page_title_quiz_commitment'));
  const { poolsId, action } = props;
  const isTop = nav.isTop();
  const timeoutRef = useRef<NodeJS.Timeout | null>(null);
  const isMountedRef = useRef(true);
  const { replaceAndWait } = useAwaitableRouter();
  const router = useRouter();

  const { userData, userData$ } = useUserData();
  const [userBalance] = useUserBalance(lang);
  // 5.4i: entries pay themselves, play credit first, then the balance; no code to pick.
  const { summary: playCredit, load: loadPlayCredit, reload: reloadPlayCredit } = usePlayCredit(lang);
  useEffect(() => { loadPlayCredit(); }, [loadPlayCredit]);
  const [transactionModels, demandTransactionModels, setTransactionModels] = useTransactionModel(lang);

  const [currentQuiz, setCurrentQuiz] = useState<UserDisplayQuizTopicModel | null>(null);
  const getActiveQuizObj = useObject<UserDisplayQuizTopicModel | null>('getActiveQuiz', { global: true, scope: 'quiz-topics' });
  const getQuizByPoolsIdObj = useObject<(id: string) => UserDisplayQuizTopicModel | undefined>('getQuizByPoolsId', { global: true, scope: 'quiz-topics' });
  const getCodeQuizObj = useObject<UserDisplayQuizTopicModel | null>('getCodeQuiz', { global: true, scope: 'quiz-topics' });
  const [selectedRedeemCodeModel, setSelectedRedeemCodeModel] = useState<RedeemCodeModel | null>(null);
  const [quizLoading, setQuizLoading] = useState(false);
  const [error, setError] = useState('');
  const [infoState, setInfoState] = useState('');
  const [notice, setNotice] = useState('');
  const autoStarted = useRef(false);

  const [withdrawBottomViewerId, withdrawBottomController, withdrawBottomIsOpen] = useBottomController();

  const [activeQuiz, , setActiveQuizTopicModel] = useActiveQuiz(lang);
  const [membersCount, setMembersCount] = useState<number | null>(null);

  const [quizInfoBottomViewerId, quizInfoBottomController, quizInfoBottomIsOpen, , quizInfoBottomRef] = useBottomController();

  const { controlDisplayMessage, closeDisplay } = useQuizDisplay();

  const [toQuizLoading, setToQuizLoading] = useState(false);
  const leaveDialog = useDialog();


  useProvideObject<PinData>('pin_controller', () => {
    return {
      inUse: currentQuiz !== null,
      action: async (pin: string) => {
        withdrawBottomController.open();
        await handleEngage(pin);
      }
    };
  }, { scope: 'pin_scope', dependencies: [currentQuiz, selectedRedeemCodeModel] });

  // Use a ref so handlePoolChange always reads the latest currentQuiz without
  // needing to be recreated on every render. Without this, the useEffect that
  // attaches the listener only re-runs when handlePoolChange identity changes,
  // meaning a DELETE event that arrives while currentQuiz is still null (first
  // render) is silently dropped — leaving the user on a stale page.
  const currentQuizRef = useRef<UserDisplayQuizTopicModel | null>(null);
  useEffect(() => {
    currentQuizRef.current = currentQuiz;
  }, [currentQuiz]);

  useEffect(() => {
    if (!activeQuiz) return;
    setCurrentQuiz(activeQuiz);
  }, [activeQuiz]);

  // Subscribe to changes
  const handlePoolChange = useCallback((event: PoolChangeEvent) => {
    const { eventType, newRecord: quizPool, oldRecordId: eventPoolsId } = event;
    // Read from ref so we always have the latest value even if the closure is stale
    const quiz = currentQuizRef.current;
    if (!quiz) return;

    // Early return if pool ID doesn't match
    if (quizPool?.poolsId !== quiz?.quizPool?.poolsId && eventPoolsId !== quiz?.quizPool?.poolsId) {
      return;
    }

    if (eventType === 'DELETE' && eventPoolsId === quiz.quizPool?.poolsId) {
      if (isTop) {
        // Stop the polling loop — the pool no longer exists so further
        // fetchPoolMembers calls would throw errors silently forever.
        if (timeoutRef.current) {
          clearTimeout(timeoutRef.current);
          timeoutRef.current = null;
        }
        setInfoState('deleted');
        closeDisplay();
        withdrawBottomController.close();
        quizInfoBottomController.open();
      }
    } else if (quizPool && quizPool.poolsId === quiz.quizPool?.poolsId) {

      // Update the pool
      const topicModel = UserDisplayQuizTopicModel.from(quiz);
      const renewedPool = topicModel?.quizPool?.getStreamedUpdate(quizPool);
      setCurrentQuiz(topicModel.copyWith({ quizPool: renewedPool }));
      fetchPoolMembers(quiz);
      // _quiz_02: a pool that cannot run is cancelled (kept, not deleted): say so, entry back.
      if (quizPool.poolsJob === 'PoolJob.cancelled' && isTop) {
        setInfoState('cancelled');
        closeDisplay();
        withdrawBottomController.close();
        quizInfoBottomController.open();
        return;
      }
      //         something else
      // old status was active, ended
      if (quizPool.poolsJob === 'PoolJob.pool_ended') {
        if (isTop) {
          setInfoState('closed');
          closeDisplay();
          quizInfoBottomController.open();
        }
      }

    }
  }, [isTop, closeDisplay, withdrawBottomController, quizInfoBottomController]);

  useEffect(() => {

    const activeQuiz = getActiveQuizObj.isProvided ? getActiveQuizObj.getter() : null;
    const quizById = getQuizByPoolsIdObj.isProvided ? (getQuizByPoolsIdObj.getter() ? getQuizByPoolsIdObj.getter()(poolsId) : null) : null;
    const codeQuiz = getCodeQuizObj.isProvided ? getCodeQuizObj.getter() : null;
    const resolvedQuiz =
      action === 'active'
        ? activeQuiz
        : action === 'code' ? codeQuiz : quizById;
    const getQuiz = resolvedQuiz;
    const isProvided = action === 'active' ? getActiveQuizObj.isProvided : action === 'code' ? getCodeQuizObj.isProvided : getQuizByPoolsIdObj.isProvided;

    if (getQuiz && !currentQuiz) {
      fetchPoolMembers(getQuiz);
      setCurrentQuiz(getQuiz);
      if (getQuiz.quizPool?.poolsJob && getQuiz.quizPool?.poolsJobEndAt) {
        controlDisplayMessage(getQuiz.quizPool.poolsJob, getQuiz.quizPool.poolsJobEndAt);
      }
    } else if (isProvided && isTop && !getQuiz) {
      nav.popToRoot();
    }
  }, [poolsId, isTop, action, controlDisplayMessage, getActiveQuizObj.isProvided, getCodeQuizObj.isProvided]);

  useEffect(() => {
    poolsSubscriptionManager.attachListener(handlePoolChange, !currentQuiz);

    return () => {
      poolsSubscriptionManager.removeListener(handlePoolChange);
    };

  }, [handlePoolChange]);

  // ✅ Clean lifecycle management with embedded hook
  usePageLifecycle(nav, {
    onResume: ({ stack, current }) => {
      if (currentQuiz) fetchPoolMembers(currentQuiz);
      if (currentQuiz?.quizPool?.poolsJob && currentQuiz?.quizPool?.poolsJobEndAt) {
        controlDisplayMessage(currentQuiz.quizPool.poolsJob, currentQuiz.quizPool.poolsJobEndAt);
      }
    }
  }, [currentQuiz]);

  // Function to engage quiz API call
  const engageQuiz = async (jwt: string, data: any): Promise<EngageQuizResponse> => {
    // Direct → quiz API Gateway so the authorizer sees the real client IP for the country gate.
    const proxyUrl = 'https://elfoxu5sxf.execute-api.eu-north-1.amazonaws.com/prod/join';

    try {
      const response = await fetch(proxyUrl, {
        method: 'POST',
        headers: {
          'Authorization': `Bearer ${jwt}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify(data),
      });
      return await response.json();
    } catch (error) {
      console.error("Engage Quiz API error:", error);
      throw error;
    }
  };

  // Function to leave quiz API call
  const leaveQuiz = async (jwt: string, data: any): Promise<LeaveQuizResponse> => {
    const proxyUrl = 'https://elfoxu5sxf.execute-api.eu-north-1.amazonaws.com/prod/leave';

    try {
      const response = await fetch(proxyUrl, {
        method: 'POST',
        headers: {
          'Authorization': `Bearer ${jwt}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify(data),
      });
      return await response.json();
    } catch (error) {
      console.error("Leave Quiz API error:", error);
      throw error;
    }
  };

  const handleLeave = async () => {
    if (!userData || !currentQuiz) return;
    setNotice('');
    leaveDialog.open();
  };

  const confirmLeave = async () => {
    if (!userData) return;

    try {
      setQuizLoading(true);

      const jwt = await ensureSession();

      if (!jwt) {
        console.log('no JWT token');
        setQuizLoading(false);
        setError(t('error_occurred'));
        return;
      }

      const requestData = {
        locale: lang,
      };

      const leave = await leaveQuiz(jwt, requestData);
      const status = leave.status;

      if (status === 'PoolActive.success') {
        if (currentQuiz?.quizPool?.poolsId) poolsSubscriptionManager.removeQuizTopicPool(currentQuiz.quizPool.poolsId);
        setActiveQuizTopicModel(null);
        const updatedModels = transactionModels.filter(
          (m) => m.poolsId !== leave.pools_id
        );
        setTransactionModels(updatedModels);
        if (isTop) {
          setInfoState('left');
          closeDisplay();
          quizInfoBottomController.open();
        }
      } else if (status === 'PoolActive.no_active' && currentQuiz) {
        if (currentQuiz?.quizPool?.poolsId) poolsSubscriptionManager.removeQuizTopicPool(currentQuiz.quizPool.poolsId);
        setActiveQuizTopicModel(null);
        const updatedModels = transactionModels.filter(
          (m) => m.poolsId !== leave.pools_id
        );
        setTransactionModels(updatedModels);
        if (isTop) {
          setInfoState('left');
          closeDisplay();
          quizInfoBottomController.open();
        }
      } else {
        setNotice(t(status === 'PoolActive.blocked' ? 'aq_leave_blocked' : 'aq_leave_failed'));
      }
      setQuizLoading(false);
      leaveDialog.close();

    } catch (error: any) {
      console.error("Top up error:", error);
      setQuizLoading(false);
      leaveDialog.close();
      setError(t('error_occurred'));
    }
  };

  const getUserPin = () => {
    withdrawBottomController.close();
    nav.pushWith('pin', { requireObjects: ['pin_controller'] });
  }

  const handleEngage = async (userPin: string) => {
    if (!userData || !currentQuiz) return;

    try {
      setQuizLoading(true);
      setError('');
      const jwt = await ensureSession();

      if (!jwt) {
        console.log('no JWT token');
        setQuizLoading(false);
        withdrawBottomController.close();
        setError(t('error_occurred'));
        return;
      }

      // Bug fix: poolsId must be explicitly validated before building the request.
      // currentQuiz.quizPool?.poolsId can be undefined if the pool was deleted
      // between page load and the join attempt. JSON.stringify silently drops
      // undefined values, so the backend receives no p_pool_id and treats the
      // request as an engage (create-new-pool) call — the user accidentally joins
      // a random pool. We must abort here instead.
      const resolvedPoolsId = currentQuiz.quizPool?.poolsId;
      if (!resolvedPoolsId) {
        // Pool was deleted before we even sent the request — stop the polling
        // loop the same way as the Realtime DELETE and API response paths.
        if (timeoutRef.current) {
          clearTimeout(timeoutRef.current);
          timeoutRef.current = null;
        }
        setQuizLoading(false);
        withdrawBottomController.close();
        setInfoState('deleted');
        quizInfoBottomController.open();
        return;
      }

      const requestData = {
        topicsId: currentQuiz.topicsId,
        challengeId: currentQuiz.quizPool?.challengeModel?.challengeId,
        poolsId: resolvedPoolsId,
        redeemCode: selectedRedeemCodeModel?.redeemCodeValue,
        locale: lang,
        userPin: userPin
      };

      const engagement = await engageQuiz(jwt, requestData);
      const status = engagement.status;

      if (status === 'Feature.unavailable' || status === 'Region.blocked') {
        setQuizLoading(false);
        withdrawBottomController.close();
        setError(t(status === 'Region.blocked' ? 'region_blocked' : 'feature_unavailable'));
        return;
      }


      if (status === 'PoolStatus.engaged') reloadPlayCredit();
      if (status === 'PoolStatus.engaged' || status === 'PoolStatus.this_active') {
        const quizModel = new UserDisplayQuizTopicModel(engagement.quiz_pool);
        const transaction = new TransactionModel(engagement.transaction_details);
        if (engagement.transaction_details) setTransactionModels([transaction, ...transactionModels]);

        // Gate ALL state mutations on replaceParam succeeding first.
        // If popToRoot already fired concurrently (mount effect detected a missing
        // quiz while this async call was in-flight), replaceParam returns false
        // meaning the user has already navigated away. Writing active quiz state
        // and subscribing to the pool in that case would corrupt state for a pool
        // the user never intentionally joined.
        withdrawBottomController.close();
        const replaced = await nav.replaceParam({
          poolsId: quizModel?.quizPool?.poolsId,
          action: 'active'
        });
        if (!replaced) {
          if (timeoutRef.current) {
            clearTimeout(timeoutRef.current);
            timeoutRef.current = null;
          }
          setQuizLoading(false);
          withdrawBottomController.close();
          setInfoState('deleted');
          quizInfoBottomController.open();
          return;
        }

        // Navigation succeeded — safe to commit all side-effects.
        setActiveQuizTopicModel(quizModel);
        if (quizModel?.quizPool?.poolsId) poolsSubscriptionManager.addQuizTopicPool(
          {
            poolsId: quizModel.quizPool.poolsId,
            poolsSubscriptionType: 'active'
          },
          {
            override: true,
            update: true
          }
        );
        await fetchPoolMembers(quizModel);
      } else if (status === 'PoolStatus.pinError') {
        withdrawBottomController.close();
        setQuizLoading(false);

        if (engagement.not_set) {
          await (await nav.goToGroupId('profile-stack')).push('security_verification', {
            request: 'Pin',
            isNew: true,
            returnGroup: 'quiz-stack'
          });
        } else if ((engagement.attempts_left ?? 0) > 0) {
          setError(`${t('incorrect_pin_message')} ${engagement.attempts_left} ${t('attempts_remaining')}`);
        } else if (engagement.locked_until) {
          setError(`${t('pin_locked_message')} ${t('locked_until')}: ${new Date(engagement.locked_until).toLocaleString()}`);
        }
        return;
      } else if (status === 'PoolStatus.pool_no_longer_available') {
        // Stop the polling loop before showing the info sheet — the pool is
        // gone so any pending or future fetchPoolMembers calls are pointless.
        if (timeoutRef.current) {
          clearTimeout(timeoutRef.current);
          timeoutRef.current = null;
        }
        withdrawBottomController.close();
        setQuizLoading(false);
        setInfoState('deleted');
        quizInfoBottomController.open();
        return;
      } else {
        withdrawBottomController.close();
        setError(t('error_occurred'));
      }

      setQuizLoading(false);

    } catch (error: any) {
      console.error("Top up error:", error);
      setQuizLoading(false);
      withdrawBottomController.close();
      setError(t('error_occurred'));
    }
  };

  const goBack = async () => {
    await nav.pop();
    StateStack.core.clearScope('redeem_code_flow');
  };

  const fetchPoolMembers = useCallback(async (currentQuiz: UserDisplayQuizTopicModel) => {
    if (!userData || !currentQuiz?.quizPool?.poolsId) return;
    try {

      const { data, error } = await supabaseBrowser.rpc("get_pools_members_count", {
        p_pools_id: currentQuiz.quizPool.poolsId,
        p_topics_id: currentQuiz.topicsId
      });

      if (error) {
        console.error("[Members] error:", error?.message || error || 'Unknown error');
        return;
      }

      setMembersCount(data);
    } catch (err) {
      console.error("[Members] error:", err);
      return;
    }
    // 5.4c: no 10 s loop. Re-read when the pool's row changes (Realtime) and on onResume.
  }, []);

  useEffect(() => {
    isMountedRef.current = true;
    // Cleanup function
    return () => {
      isMountedRef.current = false;
      if (timeoutRef.current) {
        clearTimeout(timeoutRef.current);
      }
    };
  }, []);

  const onContinueClick = async () => {
    setToQuizLoading(true);
    if (!userData || !currentQuiz?.quizPool?.poolsId) return;

    await refreshSessionIfNeeded();

    await nav.popToRoot();
    quizInfoBottomController.close();
    await replaceAndWait(`/quiz/${currentQuiz.quizPool?.poolsId}`);
    setToQuizLoading(false);
  };

  const onExit = () => {
    quizInfoBottomController.close();
    nav.popToRoot();
  };

  // 5.4d step 6: nobody else came, so offer a free practice round on the same topic straight away.
  // 5.4d step 6: offer practice only when a round can start (practice_available, _quiz_08). Hidden on a
  // clear "not enough"; shown if the check cannot be read (the practice page then explains itself).
  const practiceKey = `practice-available:${currentQuiz?.topicsId ?? ''}`;
  const [practiceAvail, demandPracticeAvail] = useDemandState<string | null>(null, { key: practiceKey, scope: 'secondary_flow', deps: [practiceKey, lang] });
  useEffect(() => {
    if (infoState !== 'cancelled' || !currentQuiz?.topicsId) return;
    demandPracticeAvail(async ({ set }) => {
      const { data, error } = await supabaseBrowser.rpc('practice_available', { p_locale: lang, p_topic_id: currentQuiz.topicsId });
      set(error ? 'unknown' : String(data?.status ?? 'unknown'));
    });
  }, [infoState, currentQuiz?.topicsId, lang, demandPracticeAvail]);

  // popToRoot rewinds browser history (history.go), which lands as a popstate after the promise
  // resolves; a push made before that lands is undone by it. So push once the rewind has landed.
  const practiseInstead = async () => {
    const topic = currentQuiz?.topicsId;
    quizInfoBottomController.close();
    const landed = new Promise<void>((resolve) => {
      const done = () => { window.removeEventListener('popstate', done); resolve(); };
      window.addEventListener('popstate', done);
      window.setTimeout(done, 800);
    });
    await nav.popToRoot();
    await landed;
    if (topic) router.push(`/practice/${topic}`);
  };

  // Format number with commas
  const formatNumber = useCallback((num: number) => {
    return Number(num).toFixed(2).replace(/\B(?=(\d{3})+(?!\d))/g, ",").replace('.00', '');
  }, []);

  const formatStatus = useCallback((status: string) => {
    switch (status) {
      case 'PoolJob.waiting':
        return t('waiting_time');
      case 'PoolJob.extended_waiting':
        return t('extended_time');
      case 'PoolJob.pool_period':
        return t('pool_time');
      case 'PoolJob.start_pool':
        return t('starting_time');
      case 'PoolJob.pool_ended':
        return t('quiz_closed');
      default:
        return t('open_quiz');
    }
  }, []);

  const selectedChallengeModel = currentQuiz?.quizPool?.challengeModel;
  const balance = userBalance?.usersBalanceAmount ?? 0;
  const price = selectedChallengeModel?.challengePrice || 0;
  // A code picked the old way still pays first (none can be picked here now); otherwise play credit.
  const split = selectedRedeemCodeModel
    ? { credit: Math.min(selectedRedeemCodeModel.redeemCodeAmount || 0, price), balance: Math.max(price - (selectedRedeemCodeModel.redeemCodeAmount || 0), 0) }
    : entrySplit(price, playCredit);
  const bothCheck = split.balance <= balance;

  const showBottom = currentQuiz && selectedChallengeModel;

  const getIsContinueEnabled = (quiz: UserDisplayQuizTopicModel | null): boolean => {
    if (!quiz?.quizPool) return false;

    const { poolsStatus, poolsJob, poolsJobEndAt } = quiz.quizPool;
    if (poolsStatus !== 'Pools.active' || !poolsJobEndAt) return false;

    const now = new Date();
    const endAt = new Date(poolsJobEndAt);

    if (poolsJob === 'PoolJob.pool_period') return now < endAt;
    if (poolsJob === 'PoolJob.start_pool') return now >= endAt;

    return false;
  };


  const pool = currentQuiz?.quizPool;
  const job = pool?.poolsJob || '';
  const secondsLeft = useSecondsLeft(pool?.poolsJobEndAt);
  const joinedNow = membersCount ?? pool?.poolsMembersCount ?? 0;
  const maxSeats = selectedChallengeModel?.challengeMaxParticipant ?? 0;
  const minSeats = selectedChallengeModel?.challengeMinParticipant ?? 0;
  const canPlay = getIsContinueEnabled(currentQuiz) || (job === 'PoolJob.start_pool' && reached(pool?.poolsJobEndAt) && pool?.poolsStatus === 'Pools.active');
  const isOne = selectedChallengeModel?.gameModeModel?.gameModeChecker === 'GameMode.1v1';
  const prize = selectedChallengeModel && selectedChallengeModel.challengeTopShare > 0
    ? (isOne
        ? t('qc_prize_1v1', { top: formatNumber(selectedChallengeModel.challengeTopShare), second: formatNumber(selectedChallengeModel.challengeMidShare) })
        : t('qc_prize_group', { top: formatNumber(selectedChallengeModel.challengeTopShare), mid: formatNumber(selectedChallengeModel.challengeMidShare), bot: formatNumber(selectedChallengeModel.challengeBotShare) }))
    : '';
  // What happens next, in words (5.4c): the player always knows what they are waiting for.
  const next = (() => {
    if (job === 'PoolJob.waiting' || job === 'PoolJob.extended_waiting') {
      if (maxSeats > 0 && joinedNow >= maxSeats) return t('qw_next_full');
      return t('qw_next_waiting', { min: String(minSeats) });
    }
    if (job === 'PoolJob.start_pool') return canPlay ? t('qw_next_now') : t('qw_next_starting');
    if (job === 'PoolJob.pool_period') return t('qw_next_playing');
    return '';
  })();
  const seats = Math.min(maxSeats, 12);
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
    if (action !== 'active' || !canPlay || autoStarted.current || !isTop) return;
    autoStarted.current = true;
    void onContinueClick();
  }, [action, canPlay, isTop]);

  return (
    <Scaffold appBar={<Header title={action === 'active' ? t('aq_yours') : t('qw_join_title')} theme={theme} onBack={goBack} position="static" />}>
      <div className={styles.page}>
        {currentQuiz && <QuizDetailsViewer topicsModel={currentQuiz} />}

        {currentQuiz && pool && (
          <section className={styles.panel} aria-live="polite">
            <span className={styles.panelState}>{panelLabel}</span>
            {secondsLeft > 0 && <span className={styles.panelClock}>{countdown(secondsLeft)}</span>}
            {next && <span className={styles.panelNote}>{next}</span>}
            {maxSeats > 0 && (
              <button type="button" className={styles.seats} onClick={() => nav.push('pool_members', { poolsId: pool.poolsId })}>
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
        )}

        {currentQuiz && selectedChallengeModel && (
          <section className={styles.facts}>
            <span className={styles.factsLine}>{gameFacts(t, selectedChallengeModel)}</span>
            {prize && <span className={styles.prize}>{prize}</span>}
          </section>
        )}

        {currentQuiz && (
          <div className={styles.rows}>
            <QuizRuleAcceptance />
            <QuizPayoutAcceptance challengeId={selectedChallengeModel?.challengeId || ''} />
          </div>
        )}


        {notice && <p className={styles.notice} role="alert">{notice}</p>}

        {showBottom && currentQuiz && action != 'active' && (
          <button onClick={() => withdrawBottomController.open()} type="button" className={styles.primary}>
            {(selectedChallengeModel?.challengePrice ?? 0) > 0
              ? t('qc_join', { amount: formatNumber(selectedChallengeModel?.challengePrice ?? 0) })
              : t('qc_join_free')}
          </button>
        )}
        {action === 'active' && currentQuiz && (
          pool?.poolsStatus === 'Pools.open' ? (
            <button type="button" className={styles.quietWide} onClick={handleLeave} disabled={quizLoading}>
              {quizLoading ? <span className={styles.spinner} /> : t('aq_leave')}
            </button>
          ) : (
            <button type="button" className={styles.primary} onClick={onContinueClick} disabled={!canPlay || toQuizLoading}>
              {toQuizLoading ? <span className={styles.spinner} /> : t('qs_play')}
            </button>
          )
        )}
      </div>

      <leaveDialog.DialogViewer
        historyRoute="quiz-commitment-leave"
        title={t('aq_leave_title')}
        message={t('aq_leave_body')}
        buttons={[
          { text: t('aq_stay'), variant: 'secondary', disabled: quizLoading, onClick: () => leaveDialog.close() },
          { text: t('aq_leave'), variant: 'danger', loading: quizLoading, onClick: async () => { await confirmLeave(); } },
        ]}
        showCancel={false}
        closeOnBackdrop={!quizLoading}
        layoutProp={{ ...dialogLayout, margin: '16px', maxWidth: '420px', borderRadius: '16px' }}
      />

      {showBottom && action != 'active' && <BottomViewer
        id={withdrawBottomViewerId}
        isOpen={withdrawBottomIsOpen}
        onClose={withdrawBottomController.close}
        backDrop={false}
        cancelButton={{
          position: "right",
          onClick: withdrawBottomController.close,
          view: <DialogCancel />
        }}
        layoutProp={{
          backgroundColor: 'var(--bg)',
          handleColor: "#888",
          handleWidth: "48px",
          maxWidth: '800px',
          maxHeight: '88dvh'
        }}
        closeThreshold={0.2}
        zIndex={1000}
      >
        <div className={`${applyTheme(styles, 'dialogContainer')}`}>
          <div className={styles.paymentConfirmation}>
            {/* Amount */}
            <div className={styles.amountSection}>
              <div className={styles.currencyAmount}>
                <CurrencySymbol /> {formatNumber(selectedChallengeModel?.challengePrice || 0)}
              </div>
            </div>

            {/* Challenge */}
            <div className={styles.infoRow}>
              <span className={styles.infoLabel}>{t('challenge_text')}:</span>
              <span className={styles.infoValue}>
                {selectedChallengeModel?.challengeIdentity}
              </span>
            </div>

            {/* Topic */}
            <div className={styles.infoRow}>
              <span className={styles.infoLabel}>{t('topic_text')}:</span>
              <span className={styles.infoValue}>{currentQuiz.topicsIdentity}</span>
            </div>

            {/* Amount */}
            <div className={styles.infoRow}>
              <span className={styles.infoLabel}>{t('amount_text')}:</span>
              <span className={styles.infoValue}>
                <CurrencySymbol /> {selectedChallengeModel?.challengePrice}
              </span>
            </div>

            {/* Fees */}
            <div className={styles.infoRow}>
              <span className={styles.infoLabel}>{t('fee_text')}:</span>
              <span className={styles.infoValue}>0.00</span>
            </div>

            <div className={styles.divider} />
            {/* Total amount */}
            <div className={styles.infoRow}>
              <span className={styles.infoLabel}>{t('total')}:</span>
              <span className={styles.infoValue}>
                <CurrencySymbol /> {formatNumber(selectedChallengeModel?.challengePrice || 0)}
              </span>
            </div>
            {/* 5.4i: what pays it */}
            {split.credit > 0 && (
              <>
                <div className={styles.infoRow}>
                  <span className={styles.infoLabel}>{t('pcr_from_credit')}:</span>
                  <span className={styles.infoValue}><CurrencySymbol /> {formatNumber(split.credit)}</span>
                </div>
                <div className={styles.infoRow}>
                  <span className={styles.infoLabel}>{t('pcr_from_balance')}:</span>
                  <span className={styles.infoValue}><CurrencySymbol /> {formatNumber(split.balance)}</span>
                </div>
              </>
            )}
            <div className={styles.divider} />

            {/* Payment Method */}
            <div className={styles.paymentMethodSection}>
              <h3 className={styles.paymentMethodTitle}>{t('payment_method')}</h3>

              <div className={styles.walletCard}>
                <div className={styles.walletIcon}>
                  <svg width="24" height="24" viewBox="0 0 24 24" fill="none">
                    <path
                      d="M20 7H4a2 2 0 00-2 2v10a2 2 0 002 2h16a2 2 0 002-2V9a2 2 0 00-2-2z"
                      stroke="currentColor"
                      strokeWidth="2"
                    />
                    <path
                      d="M16 14a2 2 0 11-4 0 2 2 0 014 0z"
                      fill="currentColor"
                    />
                  </svg>
                </div>

                <div className={styles.walletInfo}>
                  <div className={styles.walletName}>
                    {t('pcr_title')} (
                    <span className={styles.academixBalance}>
                      <CurrencySymbol /> {formatNumber(playCredit?.balance ?? 0)}
                    </span>
                    )
                  </div>
                  <span>{playCredit?.autoUse === false ? t('pcr_sheet_off') : (playCredit?.balance ?? 0) > 0 ? t('pcr_sheet_on') : t('pcr_sheet_none')}</span>
                </div>
              </div>

              <div className={styles.walletCard}>
                <div className={styles.walletIcon}>
                  <svg width="24" height="24" viewBox="0 0 24 24" fill="none">
                    <path
                      d="M20 7H4a2 2 0 00-2 2v10a2 2 0 002 2h16a2 2 0 002-2V9a2 2 0 00-2-2z"
                      stroke="currentColor"
                      strokeWidth="2"
                    />
                    <path
                      d="M16 14a2 2 0 11-4 0 2 2 0 014 0z"
                      fill="currentColor"
                    />
                  </svg>
                </div>

                <div className={styles.walletInfo}>
                  <div className={styles.walletName}>
                    {t('wallet_text')} (
                    <span className={styles.academixBalance}>
                      <CurrencySymbol /> {formatNumber(balance)}
                    </span>
                    )
                  </div>
                  {!bothCheck && <span> {t('insufficient_balance')} </span>}
                </div>
              </div>
            </div>



            {/* Pay Button */}
            <button
              onClick={getUserPin}
              type="button"
              className={styles.continueButton}
              disabled={quizLoading || !bothCheck}
              aria-disabled={quizLoading}
            >
              {quizLoading ? <span className={styles.spinner}></span> : t('pay_text')}
            </button>
          </div>
        </div>
      </BottomViewer>}

      {currentQuiz && (action === 'active' || ['deleted', 'left', 'closed', 'cancelled'].includes(infoState)) && <BottomViewer
        ref={quizInfoBottomRef}
        id={quizInfoBottomViewerId}
        isOpen={quizInfoBottomIsOpen}
        onClose={onExit}
        backDrop={false}
        cancelButton={{
          position: "right",
          onClick: onExit,
          view: <DialogCancel />
        }}
        layoutProp={{
          backgroundColor: 'var(--bg)',
          handleColor: "#888",
          handleWidth: "48px",
        }}
        closeThreshold={0.2}
        zIndex={1000}
      >
        <div className={`${applyTheme(styles, 'dialogContainer')}`}>
          <div className={styles.infoSheet}>
            <h3 className={styles.infoTitle}>
              {infoState === 'left' ? t('aq_left_title') : infoState === 'cancelled' ? t('qw_cancelled_title') : t('pool_closed')}
            </h3>
            <p className={styles.infoBody}>
              {infoState === 'deleted' && tNode('pool_info_reason', { topic: <strong>{currentQuiz?.topicsIdentity || ''}</strong> })}
              {infoState === 'left' && t('aq_left')}
              {infoState === 'cancelled' && t(joinedNow >= minSeats && minSeats > 0 ? 'aq_cancel_failed' : 'aq_cancel_short')}
              {infoState === 'closed' && tNode('pool_already_ended', { topic: <strong>{currentQuiz?.topicsIdentity || ''}</strong> })}
            </p>
            {infoState === 'cancelled' && !(joinedNow >= minSeats && minSeats > 0) && currentQuiz?.topicsId && practiceAvail !== 'Practice.not_enough' ? (
              <>
                <p className={styles.infoBody}>{t('qw_practise_instead_body')}</p>
                <button onClick={() => void practiseInstead()} type="button" className={styles.primary}>{t('qw_practise_instead')}</button>
                <button onClick={onExit} type="button" className={styles.quietWide}>{t('qw_back_to_quizzes')}</button>
              </>
            ) : (
              <button onClick={onExit} type="button" className={styles.primary}>{t('qw_back_to_quizzes')}</button>
            )}
          </div>
        </div>
      </BottomViewer>}
    </Scaffold>
  );
}
