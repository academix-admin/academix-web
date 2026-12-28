'use client';

import { useEffect, useState, useCallback } from 'react';
import { useTheme } from '@/context/ThemeContext';
import { useLanguage } from '@/context/LanguageContext';
import styles from './quiz-challenge.module.css';
import { supabaseBrowser } from '@/lib/supabase/client';
import { Scaffold, useNav, useObject } from '@academix-admin/navigation-stack';
import { useOpen } from '@/lib/stacks/open-stack';
import PaidSoon from '@/components/PaidSoon/PaidSoon';
import { useUserData } from '@/lib/stacks/user-stack';
import { StateStack, useDemandState } from '@academix-admin/state-stack';
import {
  UserDisplayQuizTopicModel, ChallengeModel, BackendChallengeModel,
} from '@/models/user-display-quiz-topic-model';
import QuizRuleAcceptance from '../quiz_rule-acceptance/quiz_rule-acceptance';
import QuizPayoutAcceptance from '../quiz_payout-acceptance/quiz_payout-acceptance';
import QuizDetailsViewer from '../../shared/quiz-details-viewer/quiz-details-viewer';
import { Header } from '@academix-admin/header';
import { countdown } from '../quiz-page/pool-status';
import { useQuizLastChoice } from '@/lib/stacks/quiz-last-choice-stack';
import { useAwaitableRouter } from '@/hooks/useAwaitableRouter';
import { FloatingAction, FloatingActionSpacer } from '@academix-admin/app-shell';
import { useJoinGame } from '../join/use-join-game';
import JoinSheet from '../join/join-sheet';

interface QuizChallengeProps {
  topicsId: string;
  pType: string;
  /** The entry to arrive with (tonight's game); else the one played last on this topic. */
  challengeId?: string;
}

type Loaded<T> = { items: T[]; error: boolean; loaded: boolean };

const amount = (n: number) => Number(n).toLocaleString(undefined, { maximumFractionDigits: 2 });

/**
 * Choosing how to play a topic (5.4c, 22 Dec): the topic, how you play (1v1 or with others), your
 * entry (price, questions, players, what each place wins, how soon it starts), the rules and how
 * prizes are paid, then Join (useJoinGame and JoinSheet, shared with the waiting screen). Ways to play and entries live in state-stack (they lived in useState). The old page and its
 * game-mode, game-challenge and quiz-allocation parts are in _unused/academix-web/quiz-challenge-v1.
 */
export default function QuizChallenge(props: QuizChallengeProps) {
  const { theme } = useTheme();
  const { t, lang } = useLanguage();
  const nav = useNav();
  nav.title(t('page_title_quiz_challenge'));
  const { topicsId, challengeId } = props;
  const isTop = nav.isTop();
  const { games } = useOpen();

  const { userData } = useUserData();
  const [lastChoice, , setLastChoice] = useQuizLastChoice();
  const { pushAndWait } = useAwaitableRouter();
  const last = lastChoice[topicsId];

  const [currentQuiz, setCurrentQuiz] = useState<UserDisplayQuizTopicModel | null>(null);
  const getQuizByTopicsIdObj = useObject<(id: string) => UserDisplayQuizTopicModel | undefined>('getQuizByTopicsId', { global: true, scope: 'quiz-topics' });
  const [challenge, setChallenge] = useState<ChallengeModel | null>(null);
  const mode = challenge?.gameModeModel ?? null;
  // Every way to play this topic as one list of cards (5.4c, owner 22 Dec: "merge how do you want to
  // play and pick your entry... few cards that have all"). 1v1 first, then with others, each by price.
  const entriesKey = `quiz-entries:${topicsId}`;
  const [entries, demandEntries] = useDemandState<Loaded<ChallengeModel>>({ items: [], error: false, loaded: false }, { key: entriesKey, scope: 'secondary_flow', deps: [entriesKey, lang] });

  const loadEntries = useCallback(() => {
    if (!userData) return;
    demandEntries(async ({ get, set }) => {
      const { data, error } = await supabaseBrowser.rpc('fetch_quiz_challenges', { topic_id: topicsId, p_locale: lang, p_game_mode_id: null });
      if (error && get().items.length) { set(get()); return; }   // what is shown stays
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
    const wanted = challengeId ?? last?.challengeId;
    const again = wanted ? entries.items.find((c) => c.challengeId === wanted) : undefined;
    if (again) setChallenge(again);
    else if (entries.items.length === 1) setChallenge(entries.items[0]);
  }, [entries.items, challenge, challengeId, last]);

  const join = useJoinGame(challenge && currentQuiz ? { topicsId, topic: currentQuiz.topicsIdentity, challenge, poolsId: null } : null, {
    joined: async (quiz) => {
      if (challenge) setLastChoice({ ...lastChoice, [topicsId]: { gameModeId: mode?.gameModeId ?? '', challengeId: challenge.challengeId } });
      await nav.pushAndPopUntil('quiz_commitment', (entry: { key: string }) => entry.key !== 'quiz_challenge', { poolsId: quiz.quizPool?.poolsId, action: 'active' });
    },
  });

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

  const price = challenge?.challengePrice ?? 0;

  return (
    <Scaffold
      appBar={<Header title={t('qc_title')} theme={theme} onBack={() => nav.pop()} position="static" />}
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

        <PaidSoon />
        {games && <section className={styles.section} aria-labelledby="qc-pick">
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
                        <span className={styles.optionName}>{c.challengeIdentity}</span>
                        <span className={styles.optionTitle}>
                          {c.challengePrice > 0 ? t('qz_entry', { amount: amount(c.challengePrice) }) : t('qz_free')}
                        </span>
                      </span>
                      <span className={styles.optionBody}>
                        {[one ? t('qz_mode_1v1') : t('qz_mode_group'), t('qz_questions', { n: String(c.challengeQuestionCount) }), players,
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
        </section>}

        {games && challenge && (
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
        {games && challenge && currentQuiz && (
          <>
            <FloatingAction
              label={price > 0 ? t('qc_join', { amount: amount(price) }) : t('qc_join_free')}
              onClick={join.open}
              align="center"
              wide
              className={styles.fab}
            />
            <FloatingActionSpacer />
          </>
        )}
      </div>

      <JoinSheet join={join} />
    </Scaffold>
  );
}
