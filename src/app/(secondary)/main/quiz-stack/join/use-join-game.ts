'use client';

import { useCallback, useEffect, useRef, useState } from 'react';
import { useIsTop, useNav, useProvideObject } from '@academix-admin/navigation-stack';
import { useBottomController } from '@academix-admin/bottom-viewer';
import { useLanguage } from '@/context/LanguageContext';
import { useUserData } from '@/lib/stacks/user-stack';
import { useLiveBalance } from '@/lib/stacks/user-balance-stack';
import { entrySplit, usePlayCredit } from '@/lib/stacks/play-credit-stack';
import { useTransactionModel } from '@/lib/stacks/transactions-stack';
import { useActiveQuiz } from '@/lib/stacks/active-quiz-stack';
import { poolsSubscriptionManager } from '@/lib/managers/PoolsQuizTopicSubscriptionManager';
import { ChallengeModel, UserDisplayQuizTopicModel } from '@/models/user-display-quiz-topic-model';
import { TransactionModel } from '@/models/transaction-model';
import { naira } from '../../shared/ads/use-ad-dashboard';
import type { PinData } from '@/models/pin-data';
import { joinGame, type JoinOutcome } from '@/lib/play/game-service';
import { joinFailureKey } from '../join-words';

export type GameToJoin = { topicsId: string; topic: string; challenge: ChallengeModel; poolsId: string | null };

/** What the player can do about a join that did not go through; the dialog's button follows it. */
export type JoinFix = 'ok' | 'retry' | 'pin' | 'setPin' | 'topUp';
export type JoinProblem = { text: string; fix: JoinFix; pin: boolean };

/** After this long the sheet says it is slow, so a slow server never looks like a dead button. */
const SLOW_AFTER_MS = 6000;

/**
 * Joining a game, for every screen that can (ACADEMIX_PLAN Part X, row 1): what pays (play credit first,
 * then the balance), the PIN only when this device has no sitting, and what to do when it does not go
 * through. Topping up, play credit and creating a PIN open in the player's own stack; coming back reads
 * the balance again and opens the sheet where they left it. `<JoinSheet join={join} />` draws it.
 */
export function useJoinGame(game: GameToJoin | null, on: { joined: (quiz: UserDisplayQuizTopicModel) => void | Promise<void>; gone?: () => void }) {
  const { t, lang } = useLanguage();
  const nav = useNav();
  const { userData } = useUserData();
  const { balance: wallet, load: loadBalance, reload: reloadBalance } = useLiveBalance(lang);
  const { summary: credit, load: loadCredit, reload: reloadCredit } = usePlayCredit(lang);
  const [transactions, , setTransactions] = useTransactionModel(lang);
  const [, , setActiveQuiz] = useActiveQuiz(lang);
  const [sheetId, sheet, sheetOpen, , sheetRef] = useBottomController();
  const [sending, setSending] = useState(false);
  const [slow, setSlow] = useState(false);
  const [problem, setProblem] = useState<JoinProblem | null>(null);
  const busy = useRef(false);
  const comeBack = useRef(false);

  useEffect(() => {
    if (!userData) return;
    loadCredit();
    loadBalance();
  }, [userData, loadCredit, loadBalance]);

  // Back from topping up, play credit or creating a PIN: this page is on top again (onResume is for
  // tabs and the app coming back, not for a page popped off this one).
  const isTop = useIsTop();
  useEffect(() => {
    if (!isTop || !comeBack.current) return;
    comeBack.current = false;
    reloadCredit();
    void reloadBalance();
    sheet.open();
    // eslint-disable-next-line react-hooks/exhaustive-deps -- when it comes back on top, once
  }, [isTop]);

  const price = game?.challenge.challengePrice ?? 0;
  const balance = wallet?.usersBalanceAmount ?? 0;
  const split = entrySplit(price, credit);
  // Not read yet is not "short": the button waits instead of telling a player with money to top up.
  const known = price === 0 || (wallet !== null && credit !== null);
  const short = known ? Math.max(0, Math.ceil(split.balance - balance)) : 0;

  /** Leave for a page in this same stack and open the sheet again on the way back. */
  const away = (key: string, params: Record<string, unknown> = {}) => {
    comeBack.current = true;
    sheet.close();
    setProblem(null);
    void nav.push(key, params);
  };
  const askPin = () => {
    sheet.close();
    setProblem(null);
    void nav.pushWith('pin', { requireObjects: ['pin_controller'] });
  };

  const settle = async (outcome: JoinOutcome) => {
    const say = (text: string, fix: JoinFix = 'ok', pin = false) => { sheet.close(); setProblem({ text, fix, pin }); };
    switch (outcome.kind) {
      case 'joined': {
        const quiz = new UserDisplayQuizTopicModel(outcome.game);
        if (outcome.transaction) setTransactions([new TransactionModel(outcome.transaction), ...transactions]);
        setActiveQuiz(quiz);
        const id = quiz.quizPool?.poolsId;
        if (id) poolsSubscriptionManager.addQuizTopicPool({ poolsId: id, poolsSubscriptionType: 'active' }, { override: true });
        reloadCredit();
        void reloadBalance();
        sheet.close();
        await on.joined(quiz);
        return;
      }
      case 'pinRequired': askPin(); return;
      case 'pinNotSet': say(t('pin_not_set_message'), 'setPin', true); return;
      case 'pinWrong': say(t('jn_pin_wrong', { n: String(outcome.attemptsLeft) }), 'pin', true); return;
      case 'pinLocked':
        say(outcome.until ? t('jn_pin_locked_until', { time: new Date(outcome.until).toLocaleString(lang, { dateStyle: 'medium', timeStyle: 'short' }) }) : t('pin_locked_message'), 'ok', true);
        return;
      case 'gone': sheet.close(); if (on.gone) on.gone(); else say(t('qj_gone')); return;
      case 'signedOut': sheet.close(); return; // ensureSession has signed them out; the app goes to login
      case 'notSent': say(t('jn_not_sent'), 'retry'); return;
      case 'unknown': say(t('jn_unknown'), 'retry'); return;
      case 'refused':
        if (outcome.status === 'Payment.insufficient_balance') { void reloadBalance(); reloadCredit(); say(t('qj_balance'), 'topUp'); return; }
        say(t(joinFailureKey(outcome.status)));
    }
  };

  const send = async (pin: string | null) => {
    if (!game || !userData || busy.current) return;
    busy.current = true;
    setSending(true);
    setSlow(false);
    const slowly = window.setTimeout(() => setSlow(true), SLOW_AFTER_MS);
    try {
      await settle(await joinGame({ topicsId: game.topicsId, challengeId: game.challenge.challengeId, poolsId: game.poolsId, locale: lang, pin }));
    } catch (error) {
      console.error('[join]', error);
      sheet.close();
      setProblem({ text: t('jn_unknown'), fix: 'retry', pin: false });
    } finally {
      window.clearTimeout(slowly);
      busy.current = false;
      setSending(false);
      setSlow(false);
    }
  };
  // The PIN page calls back after it has gone; it must reach the latest game, not the one it opened with.
  const whatRef = useRef<string | undefined>(undefined);
  whatRef.current = game ? t('pin_join', { topic: game.topic, amount: naira(price, lang) }) : undefined;
  const sendRef = useRef(send);
  sendRef.current = send;
  useProvideObject<PinData>('pin_controller', () => ({
    inUse: game !== null,
    get what() { return whatRef.current; },
    action: async (pin: string) => { sheet.open(); await sendRef.current(pin); },
  }), { scope: 'pin_scope', dependencies: [game === null] });

  const topUp = () => away('top_up_page', short > 0 ? { amount: short } : {});
  const fix = () => {
    const what = problem?.fix;
    if (what === 'retry') { setProblem(null); sheet.open(); }
    else if (what === 'pin') askPin();
    else if (what === 'setPin') away('security_verification', { request: 'Pin', isNew: true });
    else if (what === 'topUp') topUp();
    else setProblem(null);
  };

  const open = useCallback(() => sheet.open(), [sheet]);
  return {
    game, open, sending, slow, problem, fix,
    dismissProblem: () => setProblem(null),
    pay: () => { void send(null); },
    topUp,
    playCredit: () => away('play_credit', { joining: true }),
    money: { price, balance, credit, split, short, known },
    sheet: { id: sheetId, ref: sheetRef, isOpen: sheetOpen, close: sheet.close },
  };
}
export type JoinController = ReturnType<typeof useJoinGame>;
