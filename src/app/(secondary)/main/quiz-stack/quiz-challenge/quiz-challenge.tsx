'use client';

import { useEffect, useState, useRef, useCallback } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import styles from './quiz-challenge.module.css';
import { supabaseBrowser } from '@/lib/supabase/client';
import { Scaffold, useNav, useProvideObject, useObject } from '@academix-admin/navigation-stack';
import { ensureSession } from '@/utils/checkers';
import { fetchWithTimeout } from '@/utils/timeout';
import { useUserData } from '@/lib/stacks/user-stack';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import {
  UserDisplayQuizTopicModel, ChallengeModel, BackendChallengeModel,
} from '@/models/user-display-quiz-topic-model';
import QuizRuleAcceptance from '../quiz_rule-acceptance/quiz_rule-acceptance';
import QuizPayoutAcceptance from '../quiz_payout-acceptance/quiz_payout-acceptance';
import { usePlayCredit, entrySplit } from '@/lib/stacks/play-credit-stack';
import { TransactionModel, BackendTransactionModel } from '@/models/transaction-model';
import { useTransactionModel } from '@/lib/stacks/transactions-stack';
import { BottomViewer, useBottomController } from '@academix-admin/bottom-viewer';
import { useUserBalance } from '@/lib/stacks/user-balance-stack';
import { poolsSubscriptionManager } from '@/lib/managers/PoolsQuizTopicSubscriptionManager';
import { useActiveQuiz } from '@/lib/stacks/active-quiz-stack';
import { PinData } from '@/models/pin-data';
import CurrencySymbol from '@/components/CurrencySymbol/CurrencySymbol';
import DialogCancel from '@/components/DialogCancel';
import { useDialog } from '@academix-admin/dialog-viewer';
import QuizDetailsViewer from '../../shared/quiz-details-viewer/quiz-details-viewer';
import { Header } from '@academix-admin/header';
import { dialogLayout } from '@/styles/dialog-layout';
import { countdown } from '../quiz-page/pool-status';
import { joinFailureKey } from '../join-words';
import { useQuizLastChoice } from '@/lib/stacks/quiz-last-choice-stack';
import { useAwaitableRouter } from '@/hooks/useAwaitableRouter';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';

interface QuizChallengeProps {
  topicsId: string;
  pType: string;
}

interface EngageQuizResponse {
  status: string;
  quiz_pool: any;
  transaction_details?: BackendTransactionModel;
  attempts_left?: number | null;
  locked_until?: string | null;
  not_set?: boolean | null;
}

type Loaded<T> = { items: T[]; error: boolean; loaded: boolean };
const JOIN_URL = 'https://elfoxu5sxf.execute-api.eu-north-1.amazonaws.com/prod/join';

const amount = (n: number) => Number(n).toLocaleString(undefined, { maximumFractionDigits: 2 });

/**
 * Choosing how to play a topic (5.4c, 22 Dec): the topic, how you play (1v1 or with others), your
 * entry (price, questions, players, what each place wins, how soon it starts), the rules and how
 * prizes are paid, then Join, which confirms the payment (play credit first, then the balance: 5.4i) and asks for the
 * PIN. Ways to play and entries live in state-stack (they lived in useState). The old page and its
 * game-mode, game-challenge and quiz-allocation parts are in _unused/academix-web/quiz-challenge-v1.
 */
export default function QuizChallenge(props: QuizChallengeProps) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  nav.title(t('page_title_quiz_challenge'));
  const { topicsId } = props;
  const isTop = nav.isTop();

  const { userData } = useUserData();
  const [userBalance] = useUserBalance(lang);
  const { summary: playCredit, load: loadPlayCredit, reload: reloadPlayCredit } = usePlayCredit(lang);
  useEffect(() => { loadPlayCredit(); }, [loadPlayCredit]);
  const [transactionModels, , setTransactionModels] = useTransactionModel(lang);
  const [, , setActiveQuizTopicModel] = useActiveQuiz(lang);
  const [lastChoice, , setLastChoice] = useQuizLastChoice();
  const { pushAndWait } = useAwaitableRouter();
  const last = lastChoice[topicsId];

  const [currentQuiz, setCurrentQuiz] = useState<UserDisplayQuizTopicModel | null>(null);
  const getQuizByTopicsIdObj = useObject<(id: string) => UserDisplayQuizTopicModel | undefined>('getQuizByTopicsId', { global: true, scope: 'quiz-topics' });
  const [challenge, setChallenge] = useState<ChallengeModel | null>(null);
  const mode = challenge?.gameModeModel ?? null;
  const [joining, setJoining] = useState(false);

  const errorDialog = useDialog();
  const pinErrorDialog = useDialog();
  const [errorText, setErrorText] = useState('');
  const [pinErrorType, setPinErrorType] = useState<'not_set' | 'incorrect' | 'locked' | null>(null);
  const [pinErrorText, setPinErrorText] = useState('');
  const [payId, payController, payIsOpen, , payRef] = useBottomController();

  // Every way to play this topic as one list of cards (5.4c, owner 22 Dec: "merge how do you want to
  // play and pick your entry... few cards that have all"). 1v1 first, then with others, each by price.
  const entriesKey = `quiz-entries:${topicsId}`;
  const [entries, demandEntries] = useDemandState<Loaded<ChallengeModel>>({ items: [], error: false, loaded: false }, { key: entriesKey, scope: 'secondary_flow', deps: [entriesKey, lang] });

  const loadEntries = useCallback(() => {
    if (!userData) return;
    demandEntries(async ({ set }) => {
      const { data, error } = await supabaseBrowser.rpc('fetch_quiz_challenges', { topic_id: topicsId, p_locale: lang, p_game_mode_id: null });
      const items: ChallengeModel[] = error ? [] : (data || []).map((row: BackendChallengeModel) => new ChallengeModel(row));
      const oneFirst = (c: ChallengeModel) => (c.gameModeModel?.gameModeChecker === 'GameMode.1v1' ? 0 : 1);
      items.sort((a, b) => oneFirst(a) - oneFirst(b) || a.challengePrice - b.challengePrice);
      set({ items, error: !!error, loaded: true });
    });
  }, [userData, demandEntries, lang, topicsId]);

  useEffect(() => { loadEntries(); }, [loadEntries]);
  const retryEntries = () => { StateStack.core.resetDemand('secondary_flow', entriesKey); loadEntries(); };

  // 5.4d: arrive ready. The card joined last time on this topic (or the only card) is chosen again,
  // so Join is one tap.
  useEffect(() => {
    if (challenge || entries.items.length === 0) return;
    const again = last ? entries.items.find((c) => c.challengeId === last.challengeId) : undefined;
    if (again) setChallenge(again);
    else if (entries.items.length === 1) setChallenge(entries.items[0]);
  }, [entries.items, challenge, last]);

  useProvideObject<PinData>('pin_controller', () => ({
    inUse: challenge !== null,
    action: async (pin: string) => {
      payController.open();
      await handleEngage(pin);
    },
  }), { scope: 'pin_scope', dependencies: [challenge] });

  // The topic comes from the Quiz tab's lists; opened from anywhere else (Play again, a link), it is
  // read from the database (nav.push carries ids, never records).
  useEffect(() => {
    if (currentQuiz?.topicsId === topicsId) return;
    const quiz = getQuizByTopicsIdObj.isProvided ? getQuizByTopicsIdObj.getter()?.(topicsId) : undefined;
    if (quiz) { setCurrentQuiz(quiz); return; }
    if (!userData) return;
    let alive = true;
    supabaseBrowser.rpc('get_quiz_topic_by_id', { p_locale: lang, p_topic_id: topicsId }).then(({ data }) => {
      if (!alive) return;
      if (data) setCurrentQuiz(new UserDisplayQuizTopicModel(data));
      else if (isTop) nav.popToRoot();
    });
    return () => { alive = false; };
  }, [getQuizByTopicsIdObj.isProvided, topicsId, isTop, userData, lang]);

  const fail = (status: string | null | undefined) => {
    setErrorText(t(joinFailureKey(status)));
    errorDialog.open();
  };

  // PIN once per sitting (5.4d, _quiz_05): Pay tries without the PIN first; the server asks for it only
  // when this device has no sitting (30 min, a few games), and then the PIN screen opens.
  const handleEngage = async (userPin: string | null) => {
    if (!userData || !challenge) return;
    try {
      setJoining(true);
      const jwt = await ensureSession();
      if (!jwt) {
        payController.close();
        fail(null);
        return;
      }
      // Identity, demographics, country and the quiz feature gate are checked server-side; the
      // client sends only what it chose. Straight to the API Gateway so the real client IP is used.
      const response = await fetchWithTimeout(JOIN_URL, {
        method: 'POST',
        headers: { Authorization: `Bearer ${jwt}`, 'Content-Type': 'application/json' },
        body: JSON.stringify({
          topicsId, challengeId: challenge.challengeId, poolsId: null,
          locale: lang, ...(userPin ? { userPin } : {}),
        }),
      }, 20000, 'Quiz engagement');
      const engagement: EngageQuizResponse = await response.json();
      const status = engagement.status;

      if (status === 'PoolStatus.engaged') reloadPlayCredit();
      if (status === 'PoolStatus.engaged' || status === 'PoolStatus.this_active') {
        const quizModel = new UserDisplayQuizTopicModel(engagement.quiz_pool);
        if (engagement.transaction_details) setTransactionModels([new TransactionModel(engagement.transaction_details), ...transactionModels]);
        const poolsId = quizModel?.quizPool?.poolsId;
        if (poolsId) poolsSubscriptionManager.addQuizTopicPool({ poolsId, poolsSubscriptionType: 'active' });
        nav.provideObject('getActiveQuiz', () => () => quizModel, { global: true, scope: 'active-quiz' });
        setActiveQuizTopicModel(quizModel);
        setLastChoice({ ...lastChoice, [topicsId]: { gameModeId: mode?.gameModeId ?? '', challengeId: challenge.challengeId } });
        payController.close();
        await nav.pushAndPopUntil('quiz_commitment', (entry: any) => entry.key === 'quiz_page', { poolsId, action: 'active' });
      } else if (status === 'PoolStatus.pinRequired') {
        getUserPin();
      } else if (status === 'PoolStatus.pinError') {
        payController.close();
        if (engagement.not_set) {
          setPinErrorType('not_set');
          setPinErrorText(t('pin_not_set_message'));
        } else if ((engagement.attempts_left ?? 0) > 0) {
          setPinErrorType('incorrect');
          setPinErrorText(`${t('incorrect_pin_message')} ${engagement.attempts_left} ${t('attempts_remaining')}`);
        } else {
          setPinErrorType('locked');
          setPinErrorText(engagement.locked_until
            ? `${t('pin_locked_message')} ${t('locked_until')}: ${new Date(engagement.locked_until).toLocaleString()}`
            : t('pin_locked_message'));
        }
        pinErrorDialog.open();
      } else {
        payController.close();
        fail(status);
      }
    } catch (error) {
      console.error('[QuizChallenge] join:', error);
      payController.close();
      fail(null);
    } finally {
      setJoining(false);
    }
  };

  const goBack = async () => {
    await nav.pop();
    StateStack.core.clearScope('redeem_code_flow');
  };

  const price = challenge?.challengePrice ?? 0;
  const balance = userBalance?.usersBalanceAmount ?? 0;
  // 5.4i: play credit pays first (unless switched off), the balance the rest; the server decides.
  const split = entrySplit(price, playCredit);
  const fromCode = split.credit;
  const fromWallet = split.balance;
  const enough = balance >= fromWallet;

  const getUserPin = () => {
    payController.close();
    nav.pushWith('pin', { requireObjects: ['pin_controller'] });
  };

  const goTopUp = async () => {
    payController.close();
    await (await nav.goToGroupId('payment-stack')).push('top_up_page');
  };
  const goPlayCredit = async () => {
    payController.close();
    await (await nav.goToGroupId('payment-stack')).push('play_credit');
  };

  return (
    <Scaffold
      appBar={<Header title={t('qc_title')} theme={theme} onBack={goBack} position="static" />}
    >
      <div className={styles.page}>
        {currentQuiz && <QuizDetailsViewer topicsModel={currentQuiz} />}

        {/* 5.4g (owner, 22 Dec): the competition feel before any money. */}
        <button type="button" className={styles.practice} onClick={() => void pushAndWait(`/practice/${topicsId}`)}>
          <span className={styles.practiceIcon} aria-hidden="true">
            <svg width="20" height="20" viewBox="0 0 24 24"><path d="M12 3v3M12 18v3M3 12h3M18 12h3M12 8a4 4 0 1 0 0 8 4 4 0 0 0 0-8z" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" /></svg>
          </span>
          <span className={styles.practiceWords}>
            <span className={styles.practiceTitle}>{t('pr_first_title')}</span>
            <span className={styles.practiceBody}>{t('pr_first_body')}</span>
          </span>
          <svg className={styles.practiceGo} width="18" height="18" viewBox="0 0 24 24" aria-hidden="true"><path d="M9 6l6 6-6 6" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
        </button>

        <section className={styles.section} aria-labelledby="qc-pick">
          <h2 id="qc-pick" className={styles.heading}>{t('qc_pick_title')}</h2>
          <p className={styles.hint}>{t('qc_pick_hint')}</p>
          {!entries.loaded && <div className={styles.skeleton} aria-hidden="true" />}
          {entries.loaded && entries.error && (
            <div className={styles.state}>
              <p>{t('qc_load_failed')}</p>
              <button type="button" className={styles.quiet} onClick={retryEntries}>{t('try_again')}</button>
            </div>
          )}
          {entries.loaded && !entries.error && entries.items.length === 0 && (
            <div className={styles.state}><p>{t('qc_modes_empty')}</p></div>
          )}
          {entries.items.length > 0 && (
            <div className={styles.options} role="radiogroup" aria-labelledby="qc-pick">
              {entries.items.map((c) => {
                const on = challenge?.challengeId === c.challengeId;
                const one = c.gameModeModel?.gameModeChecker === 'GameMode.1v1';
                const players = c.challengeMaxParticipant > c.challengeMinParticipant
                  ? t('qc_players_range', { min: String(c.challengeMinParticipant), max: String(c.challengeMaxParticipant) })
                  : t('qc_players', { n: String(c.challengeMinParticipant) });
                const prize = one
                  ? t('qc_prize_1v1', { top: amount(c.challengeTopShare), second: amount(c.challengeMidShare) })
                  : t('qc_prize_group', { top: amount(c.challengeTopShare), mid: amount(c.challengeMidShare), bot: amount(c.challengeBotShare) });
                return (
                  <button key={c.challengeId} type="button" role="radio" aria-checked={on}
                    className={on ? `${styles.option} ${styles.optionOn}` : styles.option} onClick={() => setChallenge(c)}>
                    <span className={styles.radio} aria-hidden="true" />
                    <span className={styles.optionWords}>
                      <span className={styles.optionTop}>
                        <span className={styles.optionMode}>{one ? t('qz_mode_1v1') : t('qz_mode_group')}</span>
                        <span className={styles.optionTitle}>
                          {c.challengePrice > 0 ? t('qz_entry', { amount: amount(c.challengePrice) }) : t('qz_free')}
                        </span>
                      </span>
                      <span className={styles.optionBody}>
                        {[t('qz_questions', { n: String(c.challengeQuestionCount) }), players,
                          c.challengeWaitingTime ? t('qc_wait', { time: countdown(c.challengeWaitingTime) }) : null]
                          .filter(Boolean).join(' · ')}
                      </span>
                      <span className={styles.prize}>{prize}</span>
                    </span>
                  </button>
                );
              })}
            </div>
          )}
        </section>

        {challenge && (
          <section className={styles.section} aria-labelledby="qc-before">
            <h2 id="qc-before" className={styles.heading}>{t('qc_before')}</h2>
            <div className={styles.rows}>
              <QuizRuleAcceptance />
              <QuizPayoutAcceptance challengeId={challenge.challengeId} />
            </div>
          </section>
        )}

        {/* Owner, 22 Dec: Join floats at the tab bar's line (app-shell FloatingAction), always in reach and
            never under the bar; the spacer lets the end of the page scroll clear of it. */}
        {challenge && currentQuiz && (
          <>
            <FloatingAction
              label={price > 0 ? t('qc_join', { amount: amount(price) }) : t('qc_join_free')}
              onClick={() => payController.open()}
              align="center"
              wide
              className={styles.fab}
            />
            <FloatingActionSpacer />
          </>
        )}
      </div>

      {challenge && currentQuiz && (
        <BottomViewer
          ref={payRef}
          historyRoute="quiz-challenge-pay"
          id={payId}
          isOpen={payIsOpen}
          onClose={payController.close}
          cancelButton={{ position: 'right', onClick: payController.close, view: <DialogCancel /> }}
          layoutProp={{ backgroundColor: 'var(--bg)', handleColor: 'var(--line)', handleWidth: '48px', maxWidth: '560px', maxHeight: '88dvh' }}
          closeThreshold={0.2}
          zIndex={1000}
        >
          <div className={styles.sheet}>
            <h3 className={styles.sheetTitle}>{t('qc_pay_title')}</h3>
            <p className={styles.sheetAmount}><CurrencySymbol /> {amount(price)}</p>
            <dl className={styles.facts}>
              <div><dt>{t('topic_text')}</dt><dd>{currentQuiz.topicsIdentity}</dd></div>
              <div><dt>{t('qc_way')}</dt><dd>{mode?.gameModeChecker === 'GameMode.1v1' ? t('qz_mode_1v1') : t('qz_mode_group')}</dd></div>
              <div><dt>{t('qc_row_entry')}</dt><dd><CurrencySymbol /> {amount(price)}</dd></div>
              <div><dt>{t('qc_row_fee')}</dt><dd><CurrencySymbol /> 0</dd></div>
            </dl>
            <h4 className={styles.sheetSub}>{t('qc_pay_with')}</h4>
            <div className={styles.method}>
              <span className={styles.methodWords}>
                <span className={styles.methodName}>{t('pcr_title')}</span>
                <span className={styles.methodNote}>
                  {playCredit?.autoUse === false
                    ? t('pcr_sheet_off')
                    : fromCode > 0 ? t('pcr_pays', { amount: amount(fromCode), balance: amount(playCredit?.balance ?? 0) }) : t('pcr_sheet_none')}
                </span>
              </span>
              <button type="button" className={styles.quiet} onClick={() => void goPlayCredit()}>{t('pcr_manage')}</button>
            </div>
            <div className={styles.method}>
              <span className={styles.methodWords}>
                <span className={styles.methodName}>{t('qc_wallet')}</span>
                <span className={enough ? styles.methodNote : `${styles.methodNote} ${styles.short}`}>
                  {enough
                    ? t('qc_wallet_pays', { amount: amount(fromWallet), balance: amount(balance) })
                    : t('qc_wallet_short', { balance: amount(balance) })}
                </span>
              </span>
              {!enough && <button type="button" className={styles.quiet} onClick={goTopUp}>{t('qc_top_up')}</button>}
            </div>
            <button type="button" className={styles.primary} onClick={() => void handleEngage(null)} disabled={!enough || joining}>
              {joining ? <span className={styles.spinner} aria-label={t('loading')} /> : t('qc_pay', { amount: amount(price) })}
            </button>
            <p className={styles.sheetNote}>{t('qc_pay_note')}</p>
          </div>
        </BottomViewer>
      )}

      <pinErrorDialog.DialogViewer
        historyRoute="quiz-challenge-pin"
        title={t('pin_error')}
        message={pinErrorText}
        buttons={[{
          text: pinErrorType === 'not_set' ? t('qc_set_pin') : t('ok_text'),
          variant: 'primary',
          onClick: async () => {
            pinErrorDialog.close();
            if (pinErrorType === 'not_set') {
              setPinErrorType(null);
              await (await nav.goToGroupId('profile-stack')).push('security_verification', { request: 'Pin', isNew: true, returnGroup: 'quiz-stack' });
            }
          },
        }]}
        showCancel={pinErrorType === 'not_set'}
        cancelText={t('cancel_text')}
        closeOnBackdrop={false}
        layoutProp={{ ...dialogLayout, margin: '16px', maxWidth: '420px', borderRadius: '16px' }}
      />

      <errorDialog.DialogViewer
        historyRoute="quiz-challenge-error"
        title={t('qj_title')}
        message={errorText}
        buttons={[{ text: t('ok_text'), variant: 'primary', onClick: () => errorDialog.close() }]}
        showCancel={false}
        closeOnBackdrop
        layoutProp={{ ...dialogLayout, margin: '16px', maxWidth: '420px', borderRadius: '16px' }}
      />
    </Scaffold>
  );
}
